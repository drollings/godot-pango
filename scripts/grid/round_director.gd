class_name RoundDirector
extends GameSystemBase

## Extracted from GridBoard; operates on typed MatchState and collaborators.
## Host is used only for public Node2D transform/redraw needs.

func _clear_board_nodes() -> void:
	for child in host.get_children():
		host.remove_child(child)
		child.queue_free()
	blocks.clear()
	sliding_blocks.clear()
	pushed_blocks.clear()
	enemies.clear()
	player = null
	state.block_count = 0
	state.diamond_count = 0
	state.active_visual_blocks.clear()
	state.stunned_enemies.clear()
	state.resolution_scan_count = 0
	state.full_enemy_scan_count = 0
	state.full_block_scan_count = 0
	state.timing_sample_count = 0
	state.overlap_sweep_needed = false


func _clear_effects() -> void:
	if not effects_enabled or services == null:
		return
	services.clear_effects()

## Live diamond blocks anywhere on the board (stationary + sliding + pushed).
## Hard invariant: never more than GameConfig.MAX_DIAMOND_BLOCKS_PER_LEVEL (3).

func load_round(cfg: LevelConfig) -> void:
	_clear_board_nodes()
	_clear_effects()

	config = cfg
	# Hive anger resets for the new level BEFORE any enemy spawns below
	# (Enemy.setup syncs its angry flag from bees_angry; resetting later would
	# let a reused board carry the previous level's anger into the opening wave).
	bees_angry = false
	bee_madness = 0
	host.position = board_origin
	var parse_result := cfg.parse_layout_typed()
	if not parse_result.is_ok():
		return
	var parsed := parse_result.layout
	state.apply_parsed_layout(cfg, parsed)

	var seed_val := cfg.seed
	if services != null:
		seed_val += services.get_seed_base()
	rng.seed = seed_val

	# Instantiate blocks from layout.
	for c in parsed.block_cells:
		factory.spawn_block(host, state, c, Block.Kind.BLOCK, config.block_durability, hatch_cells.has(c))
	for c in parsed.diamond_cells:
		factory.spawn_block(host, state, c, Block.Kind.DIAMOND, config.block_durability, false)

	# Spawn player.
	factory.spawn_player(host, state, player_spawn, cfg)

	quota_total = mini(GameConfig.MAX_QUOTA_BEES, maxi(1, cfg.enemy_count))  ## Quota caps at 16 bees.
	var n_init := clampi(cfg.initial_enemies, 0, mini(quota_total, maxi(1, cfg.max_active_enemies)))
	pending_spawn_budget = maxi(0, quota_total - n_init)

	var used_init: Dictionary = {}
	for i in range(n_init):
		var sc: Vector2i = enemy_spawn_cells[i] if i < enemy_spawn_cells.size() else Vector2i(-1, -1)
		if sc == Vector2i(-1, -1) or used_init.has(sc) or not can_enemy_enter(sc) or sc == player_spawn:
			var info := _pick_spawn_cell()
			sc = info["cell"] as Vector2i
		used_init[sc] = true
		factory.spawn_enemy(host, state, sc, minf(cfg.spawn_telegraph_duration, 1.05), null)

	state.reset_round_progress(cfg)
	navigation.reset()
	_update_slide_audio()
	host.mark_visual_dirty()
	events.round_loaded.emit(cfg)
	_emit_telemetry("round_loaded", {"round": cfg.round_number, "quota": quota_total})
	_notify_readout_changed()


func advance_sim(delta: float) -> void:
	if delta <= 0.0:
		return
	_sim_accum += minf(delta, 0.25)
	var steps := 0
	while _sim_accum >= GameConfig.FIXED_DT and steps < GameConfig.MAX_SUBSTEPS:
		if profile_enabled:
			var tick_t0 := Time.get_ticks_usec()
			_step_fixed(GameConfig.FIXED_DT)
			_last_tick_usec = int(Time.get_ticks_usec() - tick_t0)
			state.timing_sample_count += 1
		else:
			_step_fixed(GameConfig.FIXED_DT)
		_sim_accum -= GameConfig.FIXED_DT
		steps += 1
	if steps >= GameConfig.MAX_SUBSTEPS:
		# Preserve leftover ticks for the next call instead of discarding sim time,
		# but bound the catch-up debt to one capped frame.
		_sim_accum = minf(_sim_accum, GameConfig.FIXED_DT * float(GameConfig.MAX_SUBSTEPS))


func step_ticks(count: int) -> void:
	## Exact fixed-tick stepping helper for deterministic tests.
	for _i in range(maxi(0, count)):
		if profile_enabled:
			var tick_t0 := Time.get_ticks_usec()
			_step_fixed(GameConfig.FIXED_DT)
			_last_tick_usec = int(Time.get_ticks_usec() - tick_t0)
			state.timing_sample_count += 1
		else:
			_step_fixed(GameConfig.FIXED_DT)


func _step_fixed(dt: float) -> void:
	if game_over_active or round_over or config == null:
		return

	# Wall wave-shake animation clock (simulation-driven, deterministic).
	if _wall_shake_time_left > 0.0:
		_wall_shake_time_left = maxf(0.0, _wall_shake_time_left - dt)
		_wall_shake_elapsed += dt
		host.mark_visual_dirty()

	if player_dying:
		_death_timer -= dt
		if player != null:
			player.step_sim(dt)
		_tick_block_visuals(dt)
		if _death_timer <= 0.0 and not _death_game_over_fired:
			_death_game_over_fired = true
			_resolve_death_end()
		return

	if victory_pending:
		_victory_wait += dt
		if player != null:
			_player_prev_pos = player.pos
			player.invuln_timer = maxf(player.invuln_timer, 1.0)
			player.step_sim(dt)
		for bi in range(sliding_blocks.size() - 1, -1, -1):
			if bi < sliding_blocks.size():
				_step_sliding_block(sliding_blocks[bi], dt)
		_tick_block_visuals(dt)
		_update_slide_audio()
		if (_victory_wait >= GameConfig.ROUND_CLEAR_SETTLE_DELAY and sliding_blocks.is_empty()) or _victory_wait >= GameConfig.ROUND_CLEAR_MAX_WAIT:
			_emit_round_cleared()
		return

	round_time += dt
	anger_roll_clock += dt
	var overlap_sweep_due := state.overlap_sweep_needed
	state.overlap_sweep_needed = false
	# Every second of non-paused level time since the last death, each eligible bee
	# has a flat 1% chance to anger (seeded board.rng; anger_roll_clock resets on hit).
	var elapsed_sec := int(floor(anger_roll_clock))
	if elapsed_sec > _anger_last_second:
		_anger_last_second = elapsed_sec
		for e in enemies:
			if _is_anger_eligible(e) and rng.randf() < GameConfig.TIME_ANGER_CHANCE_PER_SECOND:
				anger_enemy(e, "time")
	if player != null:
		_player_prev_pos = player.pos
		player.step_sim(dt)
	if not pushed_blocks.is_empty() or not _just_finished_pushes.is_empty():
		_resolve_slow_push_bees()
	elif overlap_sweep_due:
		combat_system._resolve_overlapping_bees()

	for bi in range(sliding_blocks.size() - 1, -1, -1):
		if bi < sliding_blocks.size():
			_step_sliding_block(sliding_blocks[bi], dt)
	_update_slide_audio()

	_compact_enemies()
	for ei in range(enemies.size() - 1, -1, -1):
		if ei < enemies.size():
			var e: Enemy = enemies[ei]
			if is_instance_valid(e) and not e.dead:
				e.step_sim(dt)

	_tick_block_visuals(dt)

	# Block replenishment safety net: never let a wave run out of pushable blocks.
	if config.min_blocks > 0 and count_blocks() < config.min_blocks:
		_regrow_timer -= dt
		if _regrow_timer <= 0.0:
			_regrow_timer = config.regrow_interval
			regrow_blocks()

	# Reinforcements: hatch on timer when below max active cap.
	if pending_spawn_budget > 0:
		_spawn_timer -= dt
		if _spawn_timer <= 0.0:
			if _active_enemy_count() < maxi(1, config.max_active_enemies):
				start_reinforcement_now()
				_spawn_timer = config.hatch_interval
			else:
				_spawn_timer = minf(config.hatch_interval, 0.5)

	# Running over STUNNED bees squishes them (same reward/VFX as block crush).
	if player != null and not player_dying and not victory_pending:
		_check_stunned_squish()

	# Player-enemy contact.
	if player != null and not player.dying and player.invuln_timer <= 0.0:
		for e in enemies:
			if is_instance_valid(e) and not e.dead and e.is_hostile():
				if Vector2(player.pos).distance_to(e.pos) < GameConfig.PLAYER_HIT_RADIUS:
					_handle_player_hit()
					break

	# Victory check: no active enemies AND no pending reserves remaining.
	if not victory_pending and not player_dying and not round_over:
		if enemies_remaining() == 0:
			victory_pending = true
			_victory_wait = 0.0
			if player != null:
				player.invuln_timer = maxf(player.invuln_timer, GameConfig.ROUND_CLEAR_MAX_WAIT + 2.0)
			_emit_telemetry("victory_pending", {})


func _tick_block_visuals(dt: float) -> void:
	var active := state.active_visual_blocks
	var i := active.size() - 1
	while i >= 0:
		var b: Block = active[i]
		if not is_instance_valid(b) or b.destroyed or not b.tick_visual(dt):
			active.remove_at(i)
		i -= 1


func _active_enemy_count() -> int:
	_compact_enemies()
	return enemies.size()


func start_reinforcement_now() -> bool:
	if config == null or round_over or victory_pending or game_over_active:
		return false
	if pending_spawn_budget <= 0:
		return false
	var info := _pick_spawn_cell()
	var sc: Vector2i = info["cell"] as Vector2i
	if sc == Vector2i(-1, -1):
		return false
	var blk = info["block"]
	if blk != null and is_instance_valid(blk):
		blk.hatch_locked = true
		blk.hatch_progress = 0.0
		blk.mark_visual_active()
		blk.mark_visual_dirty()
	pending_spawn_budget -= 1
	var e := factory.spawn_enemy(host, state, sc, config.spawn_telegraph_duration, blk)
	_spawn_timer = config.hatch_interval
	_play_sfx("HATCH")
	if effects_enabled and services != null:
		_fx_call("spawn_telegraph_ring", tile_to_world(sc), cell_size * 0.5, GameConfig.COLOR_HUD_GOLD, 0.6)
	_emit_telemetry("hatch_start", {"cell": [sc.x, sc.y], "pending_left": pending_spawn_budget})
	_notify_readout_changed()
	return e != null


func spawn_puff_at_cell(c: Vector2i, col: Color) -> void:
	if not effects_enabled or services == null:
		return
	services.spawn_sparkle_puff(tile_to_world(c), col)


func _resolve_death_end() -> void:
	if _get_gm_lives() <= 0:
		round_time = 0.0  # Ending the game on game over leaves the timer at 0.
		game_over_active = true
		_update_slide_audio()
		if services != null:
			services.game_over()
		events.game_over_triggered.emit()
		_emit_telemetry("game_over", {})
		return
	_respawn_after_hit()


func _respawn_after_hit() -> void:
	# Respawn resets the shared hive anger/madness.
	_just_finished_pushes.clear()
	bees_angry = false
	bee_madness = 0
	for e in enemies:
		if is_instance_valid(e):
			e.angry = false
	var safe := player_spawn
	if is_wall(safe):
		safe = find_reachable_floor_cell(false)
		if safe == Vector2i(-1, -1):
			safe = player_spawn
	elif has_block_at(safe):
		if has_block_at(safe) and (blocks[safe] as Block).kind == Block.Kind.BLOCK:
			_destroy_block_entity(blocks[safe], "respawn_clear")  # intentional instant safety clear
		if has_block_at(safe):
			safe = _nearest_walkable_cell(safe)

	# Clear any enemy currently sitting on the respawn point by relocating/resetting.
	if config.reset_enemies_on_respawn:
		var used_cells: Dictionary = {safe: true}
		for e in enemies:
			if not is_instance_valid(e) or e.dead:
				continue
			var target = e.home_cell
			if not can_enemy_enter(target) or used_cells.has(target) or Vector2(target).distance_to(Vector2(safe)) < 1.5:
				target = _nearest_free_enemy_cell(target if is_in_bounds(target) else safe, used_cells, safe)
			used_cells[target] = true
			e.reset_to_spawn(target, minf(0.8, config.spawn_telegraph_duration))
	else:
		for e in enemies:
			if is_instance_valid(e) and not e.dead:
				if Vector2(e.pos).distance_to(Vector2(safe)) <= GameConfig.RESPAWN_STUN_RADIUS:
					e.apply_stun(GameConfig.RESPAWN_STUN_DURATION, true)

	# Top up grace invulnerability.
	player.reset_for_spawn(safe, config.spawn_invuln_duration)
	player_dying = false
	_death_timer = 0.0
	_spawn_timer = maxf(_spawn_timer, 1.0)
	_bfs_dirty = true
	_update_slide_audio()
	if effects_enabled and services != null:
		_fx_call("spawn_diamond_burst", tile_to_world(safe))
	events.player_respawned.emit()
	_emit_telemetry("player_respawned", {"lives": _get_gm_lives()})


func _emit_round_cleared() -> void:
	if round_over:
		return
	round_over = true
	_update_slide_audio()

	var clear_bonus := config.round_clear_base_bonus
	var raw_time_bonus := maxi(0, int((config.par_time_seconds - round_time))) * config.time_bonus_per_second
	var time_bonus := (raw_time_bonus / 10) * 10
	var total_bonus := clear_bonus + time_bonus

	var score_before := services.get_score() if services != null else 0
	if total_bonus > 0:
		_add_score(total_bonus)

	var summary := {
		"round": config.round_number,
		"round_name": config.display_name,
		"round_time": round_time,
		"enemies_crushed": round_enemies_crushed,
		"quota": quota_total,
		"crush_points": round_crush_points,
		"shatter_points": round_shatter_points,
		"diamond_points": round_diamond_points,
		"diamond_bonuses": round_diamond_bonuses,
		"best_chain": round_best_chain,
		"blocks_shattered": round_blocks_shattered,
		"clear_bonus": clear_bonus,
		"time_bonus": time_bonus,
		"total_bonus": total_bonus,
		"score_before_bonus": score_before,
		"score_after_bonus": score_before + total_bonus if services != null else total_bonus,
	}
	if services != null:
		services.round_clear(summary)
	events.round_cleared.emit(summary)
	_emit_telemetry("round_cleared", {"round": config.round_number, "total_bonus": total_bonus})


func _update_slide_audio() -> void:
	if services == null:
		return
	if sliding_blocks.size() > 0 and not (round_over or game_over_active):
		var intensity := clampf(float(sliding_blocks.size()) * 0.45, 0.3, 1.0)
		services.set_slide_active(true, intensity)
	else:
		services.stop_slide()


func _add_score(points: int) -> void:
	if points <= 0:
		return
	if services != null:
		services.add_score(points)


func _award_score(points: int, reason: String, world_pos: Vector2) -> void:
	if points <= 0:
		return
	_add_score(points)
	events.score_event.emit(points, reason, world_pos)


func _retire_node(n: Node) -> void:
	if n == null or not is_instance_valid(n):
		return
	if n.get_parent() != null:
		n.get_parent().remove_child(n)
	n.queue_free()


func _emit_telemetry(kind: String, data: Dictionary) -> void:
	events.emit_telemetry(kind, data)

# ---------------------------------------------------------------------------
# Static floor & green hatched border drawing (matches Pango micro border homage)
# ---------------------------------------------------------------------------


func _get_gm_lives() -> int:
	if services != null:
		return services.get_lives()
	return _local_lives

## When a slow-pushed block touches a bee, the bee is ALWAYS shoved away:
## first BACKWARDS relative to the bee's own facing; if that cell is not empty,
## away from the block along the push direction. Only when there is NO empty
## space to go (both destinations blocked) is the bee squished (same
## points/VFX as a block crush). Telegraphing (SPAWNING) bees are shoved when
## possible but never squished (they cannot be crushed yet).
