extends SceneTree

## Regenerates data/levels/round_01.tres .. round_10.tres as warm Pango-style mazes
## whose walkways are all one space wide (MazeBuilder).
## Run: godot --headless --path . --script res://tools/build_levels.gd

const Maze := preload("res://scripts/resources/maze_builder.gd")


func _round_specs() -> Array:
	# Base speeds below are reference speeds before global round pacing (60% on R1, +2%/round).
	return [
		{
			"path": "res://data/levels/round_01.tres",
			"round_number": 1,
			"display_name": "Pango Alley",
			"seed": 1101,
			"style": 0,
			"diamonds": 3,
			"enemy_count": 6,
			"initial_enemies": 3,
			"max_active_enemies": 4,
			"enemy_speed": 3.2,
			"player_speed": 7.6,
			"slide_speed": 22.0,
			"diamond_behavior": 0,
			"block_impact_mode": 0,
			"block_durability": 1,
			"enemy_color_index": 0,
			"par_time_seconds": 80.0,
			"combo_score_table": [400, 800, 1600, 3200, 6400],
		},
		{
			"path": "res://data/levels/round_02.tres",
			"round_number": 2,
			"display_name": "Honeycomb Maze",
			"seed": 2202,
			"style": 1,
			"diamonds": 3,
			"enemy_count": 7,
			"initial_enemies": 3,
			"max_active_enemies": 4,
			"enemy_speed": 3.5,
			"player_speed": 7.7,
			"slide_speed": 22.5,
			"diamond_behavior": 0,
			"block_impact_mode": 0,
			"block_durability": 1,
			"enemy_color_index": -1,
			"par_time_seconds": 85.0,
			"combo_score_table": [400, 800, 1600, 3200, 6400],
		},
		{
			"path": "res://data/levels/round_03.tres",
			"round_number": 3,
			"display_name": "Crack & Stun",
			"seed": 3303,
			"style": 0,
			"diamonds": 3,
			"enemy_count": 8,
			"initial_enemies": 4,
			"max_active_enemies": 4,
			"enemy_speed": 3.7,
			"player_speed": 7.7,
			"slide_speed": 23.0,
			"diamond_behavior": 0,
			"block_impact_mode": 0,
			"block_durability": 2,
			"enemy_color_index": -1,
			"par_time_seconds": 90.0,
			"combo_score_table": [400, 900, 1800, 3600, 7200],
		},
		{
			"path": "res://data/levels/round_04.tres",
			"round_number": 4,
			"display_name": "Block Stop",
			"seed": 4404,
			"style": 1,
			"diamonds": 3,
			"enemy_count": 9,
			"initial_enemies": 4,
			"max_active_enemies": 5,
			"enemy_speed": 3.9,
			"player_speed": 7.8,
			"slide_speed": 23.5,
			"diamond_behavior": 0,
			"block_impact_mode": 0,
			"block_durability": 1,
			"enemy_color_index": -1,
			"par_time_seconds": 95.0,
			"combo_score_table": [450, 900, 1800, 3600, 7200],
		},
		{
			"path": "res://data/levels/round_05.tres",
			"round_number": 5,
			"display_name": "Diamond Cross",
			"seed": 5505,
			"style": 0,
			"diamonds": 3,
			"enemy_count": 10,
			"initial_enemies": 4,
			"max_active_enemies": 5,
			"enemy_speed": 4.1,
			"player_speed": 7.9,
			"slide_speed": 24.0,
			"diamond_behavior": 0,
			"block_impact_mode": 0,
			"block_durability": 1,
			"diamond_align_points": 6000,
			"enemy_color_index": -1,
			"par_time_seconds": 95.0,
			"combo_score_table": [500, 1000, 2000, 4000, 8000],
		},
		{
			"path": "res://data/levels/round_06.tres",
			"round_number": 6,
			"display_name": "Turbo Corridors",
			"seed": 6606,
			"style": 1,
			"diamonds": 3,
			"enemy_count": 10,
			"initial_enemies": 5,
			"max_active_enemies": 5,
			"enemy_speed": 4.35,
			"player_speed": 8.0,
			"slide_speed": 26.5,
			"diamond_behavior": 0,
			"block_impact_mode": 0,
			"block_durability": 1,
			"enemy_color_index": -1,
			"par_time_seconds": 95.0,
			"combo_score_table": [500, 1100, 2200, 4400, 8800],
		},
		{
			"path": "res://data/levels/round_07.tres",
			"round_number": 7,
			"display_name": "Anchor Pillars",
			"seed": 7707,
			"style": 1,
			"diamonds": 3,
			"enemy_count": 11,
			"initial_enemies": 5,
			"max_active_enemies": 6,
			"enemy_speed": 4.55,
			"player_speed": 8.0,
			"slide_speed": 24.0,
			"diamond_behavior": 1,
			"block_impact_mode": 0,
			"block_durability": 1,
			"enemy_color_index": -1,
			"par_time_seconds": 105.0,
			"combo_score_table": [500, 1100, 2300, 4600, 9200],
		},
		{
			"path": "res://data/levels/round_08.tres",
			"round_number": 8,
			"display_name": "Shatter Fever",
			"seed": 8808,
			"style": 0,
			"diamonds": 3,
			"enemy_count": 12,
			"initial_enemies": 5,
			"max_active_enemies": 6,
			"enemy_speed": 4.8,
			"player_speed": 8.1,
			"slide_speed": 25.0,
			"diamond_behavior": 2,
			"block_impact_mode": 0,
			"block_durability": 1,
			"diamond_shatter_points": 1200,
			"enemy_color_index": -1,
			"par_time_seconds": 105.0,
			"combo_score_table": [600, 1200, 2400, 4800, 9600],
		},
		{
			"path": "res://data/levels/round_09.tres",
			"round_number": 9,
			"display_name": "Cracked Labyrinth",
			"seed": 9909,
			"style": 2,
			"diamonds": 3,
			"enemy_count": 13,
			"initial_enemies": 5,
			"max_active_enemies": 6,
			"enemy_speed": 5.0,
			"player_speed": 8.2,
			"slide_speed": 25.5,
			"diamond_behavior": 0,
			"block_impact_mode": 0,
			"block_durability": 2,
			"enemy_color_index": -1,
			"par_time_seconds": 110.0,
			"combo_score_table": [600, 1300, 2600, 5200, 10400],
		},
		{
			"path": "res://data/levels/round_10.tres",
			"round_number": 10,
			"display_name": "Pango's Maze",
			"seed": 10110,
			"style": 0,
			"diamonds": 3,
			"enemy_count": 14,
			"initial_enemies": 5,
			"max_active_enemies": 7,
			"enemy_speed": 5.2,
			"player_speed": 8.3,
			"slide_speed": 26.0,
			"diamond_behavior": 0,
			"block_impact_mode": 0,
			"block_durability": 1,
			"chase_turn_bias": 0.84,
			"chase_duration": 5.0,
			"diamond_align_points": 8000,
			"enemy_color_index": -1,
			"par_time_seconds": 120.0,
			"combo_score_table": [700, 1500, 3000, 6000, 12000],
		},
		{
			"path": "res://data/levels/round_11.tres",
			"round_number": 11,
			"display_name": "Diamond Vista",
			"seed": 12111,
			"style": 2,
			"diamonds": 3,
			"enemy_count": 15,
			"initial_enemies": 5,
			"max_active_enemies": 6,
			"enemy_speed": 5.15,
			"player_speed": 8.4,
			"slide_speed": 26.5,
			"diamond_behavior": 0,
			"block_impact_mode": 0,
			"block_durability": 1,
			"diamond_align_points": 8000,
			"enemy_color_index": -1,
			"par_time_seconds": 125.0,
			"combo_score_table": [700, 1500, 3000, 6000, 12000],
		},
		{
			"path": "res://data/levels/round_12.tres",
			"round_number": 12,
			"display_name": "Shatterworks",
			"seed": 13212,
			"style": 0,
			"diamonds": 3,
			"enemy_count": 16,
			"initial_enemies": 5,
			"max_active_enemies": 6,
			"enemy_speed": 5.3,
			"player_speed": 8.5,
			"slide_speed": 27.0,
			"diamond_behavior": 2,
			"block_impact_mode": 0,
			"block_durability": 1,
			"diamond_shatter_points": 1400,
			"enemy_color_index": -1,
			"par_time_seconds": 130.0,
			"combo_score_table": [750, 1600, 3200, 6400, 12800],
		},
		{
			"path": "res://data/levels/round_13.tres",
			"round_number": 13,
			"display_name": "Endless Crossroads",
			"seed": 14313,
			"style": 1,
			"diamonds": 3,
			"enemy_count": 16,
			"initial_enemies": 6,
			"max_active_enemies": 7,
			"enemy_speed": 5.45,
			"player_speed": 8.6,
			"slide_speed": 27.5,
			"diamond_behavior": 0,
			"block_impact_mode": 0,
			"block_durability": 2,
			"diamond_align_points": 9000,
			"enemy_color_index": -1,
			"par_time_seconds": 135.0,
			"combo_score_table": [800, 1700, 3400, 6800, 13600],
		},
		{
			"path": "res://data/levels/round_14.tres",
			"round_number": 14,
			"display_name": "Pango Prime Maze",
			"seed": 15414,
			"style": 2,
			"diamonds": 3,
			"enemy_count": 16,
			"initial_enemies": 6,
			"max_active_enemies": 7,
			"enemy_speed": 5.6,
			"player_speed": 8.7,
			"slide_speed": 28.0,
			"diamond_behavior": 0,
			"block_impact_mode": 0,
			"block_durability": 2,
			"diamond_align_points": 10000,
			"chase_turn_bias": 0.86,
			"chase_duration": 5.5,
			"enemy_color_index": -1,
			"par_time_seconds": 140.0,
			"combo_score_table": [850, 1800, 3600, 7200, 14400],
		},
	]


func _build_config(spec: Dictionary) -> LevelConfig:
	var cfg := LevelConfig.new()
	cfg.schema_version = LevelConfig.SCHEMA_VERSION
	cfg.round_number = int(spec["round_number"])
	cfg.display_name = str(spec["display_name"])
	cfg.seed = int(spec["seed"])
	cfg.layout = Maze.generate_layout(int(spec["seed"]), int(spec["style"]), int(spec["diamonds"]), 4, maxi(5, int(spec["initial_enemies"]) + 1), Maze.diamond_spacing_for_round(int(spec["round_number"])))
	cfg.enemy_count = int(spec["enemy_count"])
	cfg.initial_enemies = int(spec["initial_enemies"])
	cfg.max_active_enemies = int(spec["max_active_enemies"])
	cfg.enemy_speed = float(spec["enemy_speed"])
	cfg.player_speed = float(spec["player_speed"])
	cfg.slide_speed = float(spec["slide_speed"])
	cfg.diamond_behavior = int(spec["diamond_behavior"])
	cfg.block_impact_mode = int(spec["block_impact_mode"])
	cfg.block_durability = int(spec["block_durability"])
	cfg.par_time_seconds = float(spec["par_time_seconds"])
	var combo: Array[int] = []
	for v in spec["combo_score_table"]:
		combo.append(int(v))
	cfg.combo_score_table = combo
	cfg.enemy_color_index = int(spec["enemy_color_index"])
	cfg.min_blocks = 8
	for opt in ["diamond_align_points", "diamond_shatter_points", "chase_turn_bias", "chase_duration"]:
		if spec.has(opt):
			cfg.set(opt, spec[opt])
	return cfg


func _initialize() -> void:
	var ok := true
	for spec in _round_specs():
		var cfg := _build_config(spec)
		var parse_result := cfg.parse_layout_typed()
		if not parse_result.is_ok():
			ok = false
			continue
		var data := parse_result.layout
		var w := data.width
		var h := data.height
		var walls: PackedByteArray = data.walls
		var blocks_arr: Array[Vector2i] = data.block_cells
		var dias: Array[Vector2i] = data.diamond_cells
		var hatch: Array[Vector2i] = data.hatch_cells
		var p: Vector2i = data.player_spawn
		var es: Array[Vector2i] = data.enemy_spawns

		# 1) Verify ZERO 2x2 open floor squares -> all walkways strictly 1 tile wide.
		var two_by_two := 0
		for y in range(1, h - 2):
			for x in range(1, w - 2):
				var open_cnt := 0
				for c in [Vector2i(x, y), Vector2i(x + 1, y), Vector2i(x, y + 1), Vector2i(x + 1, y + 1)]:
					if walls[c.y * w + c.x] == 0 and not blocks_arr.has(c) and not dias.has(c):
						open_cnt += 1
				if open_cnt == 4:
					two_by_two += 1
		if two_by_two != 0:
			push_error("Round %d has %d 2x2 open squares (walkways not 1-wide!)" % [cfg.round_number, two_by_two])
			ok = false

		# 1b) Diamond blocks must NEVER spawn against a WALL or touching any other block.
		for dc in dias:
			for d in GameTuning.DIRS:
				var nb: Vector2i = dc + d
				if walls[nb.y * w + nb.x] == 1 or blocks_arr.has(nb) or dias.has(nb):
					push_error("Diamond %s touches wall/block at %s on round %d" % [str(dc), str(nb), cfg.round_number])
					ok = false

		# 2) Reachability of all E/H from P (H treated as passable-after-hatch).
		var reach := _bfs(walls, blocks_arr, dias, hatch, w, h, p)
		for e in es:
			if not reach.has(e):
				push_error("Unreachable E %s on round %d" % [str(e), cfg.round_number])
				ok = false
		for hc in hatch:
			if not reach.has(hc):
				push_error("Unreachable H %s on round %d" % [str(hc), cfg.round_number])
				ok = false
		if es.size() < cfg.initial_enemies:
			push_error("Not enough E markers on round %d" % cfg.round_number)
			ok = false
		if dias.size() > GameTuning.MAX_DIAMOND_BLOCKS_PER_LEVEL:
			push_error("More than 3 diamonds on round %d" % cfg.round_number)
			ok = false
		if dias.size() < 3 and cfg.diamond_behavior == LevelConfig.DiamondBehavior.SLIDE_AND_ALIGN_BONUS:
			push_error("Less than 3 diamonds on round %d" % cfg.round_number)
			ok = false
		# Higher rounds spread the three diamonds further apart (never against walls: checked above).
		if dias.size() >= 2:
			var min_dia_dist := 999
			for di in range(dias.size()):
				for dj in range(di + 1, dias.size()):
					min_dia_dist = mini(min_dia_dist, absi(dias[di].x - dias[dj].x) + absi(dias[di].y - dias[dj].y))
			var want_spacing := Maze.diamond_spacing_for_round(cfg.round_number)
			if min_dia_dist < want_spacing:
				push_error("Round %d diamonds too close: min distance %d < spacing %d" % [cfg.round_number, min_dia_dist, want_spacing])
				ok = false

		var err := ResourceSaver.save(cfg, str(spec["path"]))
		if err != OK:
			push_error("Failed to save %s (err %d)" % [spec["path"], err])
			ok = false
		print("=== Round %d %s (err=%d) ===" % [cfg.round_number, cfg.display_name, err])
		for row in cfg.layout:
			print("  " + row)

	print("BUILD LEVELS: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


func _bfs(walls: PackedByteArray, blocks_arr: Array[Vector2i], dias: Array[Vector2i], hatch: Array[Vector2i], w: int, h: int, start: Vector2i) -> Dictionary:
	var seen: Dictionary = {start: true}
	var q: Array[Vector2i] = [start]
	var head := 0
	while head < q.size():
		var cur := q[head]
		head += 1
		for d in GameTuning.DIRS:
			var np := cur + d
			if np.x <= 0 or np.y <= 0 or np.x >= w - 1 or np.y >= h - 1 or seen.has(np):
				continue
			if walls[np.y * w + np.x] == 1 or dias.has(np):
				continue
			if blocks_arr.has(np) and not hatch.has(np):
				continue
			seen[np] = true
			q.append(np)
	return seen
