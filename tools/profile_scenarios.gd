extends SceneTree

## Deterministic performance scenario driver covering idle, crowded, sliding,
## angry/chewing, and effects workloads. Reports tick time and operation counts.
## Run: godot --headless --path . --script res://tools/profile_scenarios.gd

const Harness := preload("res://tools/test_harness.gd")


func _initialize() -> void:
	call_deferred("_run")


func _free_board(b: GridBoard) -> void:
	if b != null and is_instance_valid(b):
		if b.get_parent() != null:
			b.get_parent().remove_child(b)
		b.free()


func _cfg(cells: Dictionary, extra: Dictionary = {}) -> LevelConfig:
	var cfg := LevelConfig.new()
	cfg.round_number = 1
	cfg.display_name = "Profile"
	cfg.seed = 4242
	cfg.layout = Harness.make_layout(15, 17, cells)
	cfg.enemy_count = int(extra.get("enemy_count", 1))
	cfg.initial_enemies = int(extra.get("initial_enemies", 0))
	cfg.max_active_enemies = int(extra.get("max_active_enemies", 6))
	cfg.min_blocks = 0
	for k in extra:
		if k in cfg:
			cfg.set(k, extra[k])
	return cfg


func _board(cfg: LevelConfig, effects: bool) -> GridBoard:
	var scene := load("res://scenes/grid_board.tscn") as PackedScene
	var b := scene.instantiate() as GridBoard
	root.add_child(b)
	b.self_driven = false
	b.effects_enabled = effects
	b.profile_enabled = true
	b.load_round(cfg)
	if b.player != null:
		b.player.invuln_timer = 100000.0
	return b


func _measure(label: String, b: GridBoard, ticks: int, fx: Node = null, effects: bool = false) -> void:
	if b.player != null:
		b.player.invuln_timer = 100000.0
	var nav := b.navigation
	var st := b.state
	var recomputes_before := nav.recompute_count
	var res_before := st.resolution_scan_count
	var en_before := st.full_enemy_scan_count
	var blk_before := st.full_block_scan_count
	var time_before := st.timing_sample_count
	var total_us := 0
	for i in range(ticks):
		if i % 120 == 0 and b.player != null:
			b.player.invuln_timer = 100000.0
		var t0 := Time.get_ticks_usec()
		b.step_ticks(1)
		if fx != null and effects:
			fx.call("tick_effects", GameTuning.FIXED_DT)
		total_us += Time.get_ticks_usec() - t0
	print(
		(
			"%s ticks=%d us_per_tick=%.1f total_us=%d bfs_recomputes=%d resolution_scans=%d full_enemy_scans=%d full_block_scans=%d active_blocks=%d blocks=%d diamonds=%d timing_samples=%d"
			% [
				label,
				ticks,
				float(total_us) / float(maxi(1, ticks)),
				total_us,
				nav.recompute_count - recomputes_before,
				st.resolution_scan_count - res_before,
				st.full_enemy_scan_count - en_before,
				st.full_block_scan_count - blk_before,
				st.active_visual_blocks.size(),
				b.count_blocks(),
				b.count_diamond_blocks(),
				st.timing_sample_count - time_before,
			]
		)
	)


func _run() -> void:
	var fx = root.get_node_or_null("EffectManager")
	if fx != null:
		fx.set("manual_drive", true)
		fx.set("effects_enabled", false)

	# No-op idle control: static board with no enemies, pushes, or pending spawns.
	var noop_cfg := _cfg({Vector2i(7, 12): "P", Vector2i(3, 8): "X", Vector2i(5, 8): "D"})
	noop_cfg.initial_enemies = 0
	noop_cfg.enemy_count = 0
	var bn := _board(noop_cfg, false)
	bn.pending_spawn_budget = 0
	bn.step_ticks(6)
	_measure("noop_idle", bn, 30)
	_free_board(bn)

	# Round 1 idle, effects off.
	var b := _board(LevelCatalog.get_round_config(1), false)
	b.step_ticks(240)
	_measure("round1_idle", b, 600)
	_free_board(b)

	# Round 1 idle, effects on with active bursts.
	b = _board(LevelCatalog.get_round_config(1), true)
	if fx != null:
		fx.set("effects_enabled", true)
		fx.call("clear_all")
		fx.call("spawn_crush_burst", Vector2(400, 400), GamePalette.ENEMY_COLORS[0], 2)
		fx.call("spawn_diamond_burst", Vector2(420, 400))
	b.step_ticks(60)
	_measure("round1_effects", b, 600, fx, true)
	if fx != null:
		fx.set("effects_enabled", false)
		fx.call("clear_all")
	_free_board(b)

	# Late round with many enemies.
	b = _board(LevelCatalog.get_round_config(14), false)
	b.step_ticks(240)
	_measure("round14_crowded", b, 600)
	_free_board(b)

	# Multiple sliding blocks.
	var rows := PackedStringArray()
	for y in range(17):
		rows.append("###############" if (y == 0 or y == 16) else "#.............#")
	var slide_cfg := _cfg({}, {"enemy_count": 1, "initial_enemies": 0})
	slide_cfg.layout = rows
	b = _board(slide_cfg, false)
	b.pending_spawn_budget = 0
	b.player.reset_for_spawn(Vector2i(7, 12), 100000.0)
	for bx in [2, 4, 6]:
		var blk := b.block_system.spawn_block_at(Vector2i(bx, 4), Block.Kind.BLOCK, false)
		b.block_system._launch_block_slide(blk, Vector2i.RIGHT)
	_measure("multi_slide", b, 120)
	_free_board(b)

	# Active anger/chew pressure.
	b = _board(LevelCatalog.get_round_config(6), false)
	b.step_ticks(240)
	if not b.enemies.is_empty():
		b.anger_enemy(b.enemies[0], "profile")
	_measure("round6_angry", b, 600)
	_free_board(b)

	if fx != null:
		fx.set("manual_drive", false)
	quit(0)
