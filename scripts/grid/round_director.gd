class_name RoundDirector
extends RefCounted

## Round lifecycle/step director operating on typed MatchState via
## BoardCommon, with explicit typed peers to the block/combat systems.

var common: BoardCommon = null
var block_system: BlockSystem = null
var combat_system: CombatSystem = null

var state: MatchState:
	get:
		return common.state if common != null else null

var services: GameServices:
	get:
		return common.legacy_services() if common != null else null


func configure(p_common: BoardCommon, p_blocks: BlockSystem, p_combat: CombatSystem) -> void:
	common = p_common
	block_system = p_blocks
	combat_system = p_combat


func _clear_board_nodes() -> void:
	for child in common.host_node().get_children():
		if child is BoardLayerNode:
			continue  # Presentation layers persist across rounds.
		common.host_node().remove_child(child)
		child.queue_free()
	state.clear_block_containers()
	state.enemies.clear()
	state.player = null
	state.active_visual_blocks.clear()
	state.stunned_enemies.clear()
	state.resolution_scan_count = 0
	state.full_enemy_scan_count = 0
	state.full_block_scan_count = 0
	state.timing_sample_count = 0
	state.overlap_sweep_needed = false


func _clear_effects() -> void:
	if not state.effects_enabled or services == null:
		return
	services.clear_effects()


## Live diamond blocks anywhere on the board (stationary + sliding + pushed).
## Hard invariant: never more than GameTuning.MAX_DIAMOND_BLOCKS_PER_LEVEL (3).

var last_load_result: LayoutParseResult = null


func prepare_round(cfg: LevelConfig) -> LayoutParseResult:
	if cfg == null:
		var invalid := LayoutParseResult.new()
		invalid.status = LayoutParseResult.Status.INVALID
		invalid.error = "null LevelConfig"
		return invalid
	return cfg.parse_layout_typed()


func commit_prepared_round(cfg: LevelConfig, prepared: LayoutParseResult) -> bool:
	if cfg == null or prepared == null or not prepared.is_ok():
		return false
	_clear_board_nodes()
	_clear_effects()

	state.config = cfg
	# Hive anger resets for the new level BEFORE any enemy spawns below
	# (Enemy.setup syncs its angry flag from bees_angry; resetting later would
	# let a reused board carry the previous level's anger into the opening wave).
	state.clear_hive_anger()
	common.host_node().position = state.board_origin
	var parsed := prepared.layout
	state.apply_parsed_layout(cfg, parsed)

	var seed_val := cfg.seed
	if services != null:
		seed_val += services.get_seed_base()
	state.rng.seed = seed_val

	# Instantiate blocks from layout.
	for c in parsed.block_cells:
		common.factory.spawn_block(common.host_node(), state, c, parsed.block_kind_at(c, Block.Kind.BLOCK), state.config.block_durability, state.hatch_cells.has(c))
	for c in parsed.diamond_cells:
		common.factory.spawn_block(common.host_node(), state, c, parsed.block_kind_at(c, Block.Kind.DIAMOND), state.config.block_durability, false)

	# Spawn player.
	common.factory.spawn_player(common.host_node(), state, state.player_spawn, cfg)

	state.quota_total = mini(GameTuning.MAX_QUOTA_BEES, maxi(1, cfg.enemy_count))  ## Quota caps at 16 bees.
	var n_init := clampi(cfg.initial_enemies, 0, mini(state.quota_total, maxi(1, cfg.max_active_enemies)))
	state.pending_spawn_budget = maxi(0, state.quota_total - n_init)

	var used_init: Dictionary = {}
	for i in range(n_init):
		var sc: Vector2i = state.enemy_spawn_cells[i] if i < state.enemy_spawn_cells.size() else Vector2i(-1, -1)
		if sc == Vector2i(-1, -1) or used_init.has(sc) or not state.can_enemy_enter(sc) or sc == state.player_spawn:
			var info := common.spawning.pick_spawn_cell()
			sc = info["cell"] as Vector2i
		used_init[sc] = true
		common.factory.spawn_enemy(common.host_node(), state, sc, minf(cfg.spawn_telegraph_duration, 1.05), null)

	state.reset_round_progress(cfg)
	common.navigation.reset()
	common.update_slide_audio()
	common.request_shake_redraw()
	common.events.round_loaded.emit(cfg)
	common.emit_telemetry("round_loaded", {"round": cfg.round_number, "quota": state.quota_total})
	common.notify_readout_changed()
	return true


func load_round_checked(cfg: LevelConfig) -> LayoutParseResult:
	var prepared: LayoutParseResult = prepare_round(cfg)
	last_load_result = prepared
	if not prepared.is_ok():
		common.events.round_load_failed.emit(prepared.error)
		return prepared
	commit_prepared_round(cfg, prepared)
	return prepared


func load_round(cfg: LevelConfig) -> void:
	last_load_result = load_round_checked(cfg)


func advance_sim(delta: float) -> void:
	if delta <= 0.0:
		return
	state.sim_accum += minf(delta, 0.25)
	var steps := 0
	while state.sim_accum >= GameTuning.FIXED_DT and steps < GameTuning.MAX_SUBSTEPS:
		if state.profile_enabled:
			var tick_t0 := Time.get_ticks_usec()
			_step_fixed(GameTuning.FIXED_DT)
			state.last_tick_usec = int(Time.get_ticks_usec() - tick_t0)
			state.timing_sample_count += 1
		else:
			_step_fixed(GameTuning.FIXED_DT)
		state.sim_accum -= GameTuning.FIXED_DT
		steps += 1
	if steps >= GameTuning.MAX_SUBSTEPS:
		# Preserve leftover ticks for the next call instead of discarding sim time,
		# but bound the catch-up debt to one capped frame.
		state.sim_accum = minf(state.sim_accum, GameTuning.FIXED_DT * float(GameTuning.MAX_SUBSTEPS))


func step_ticks(count: int) -> void:
	## Exact fixed-tick stepping helper for deterministic tests.
	for _i in range(maxi(0, count)):
		if state.profile_enabled:
			var tick_t0 := Time.get_ticks_usec()
			_step_fixed(GameTuning.FIXED_DT)
			state.last_tick_usec = int(Time.get_ticks_usec() - tick_t0)
			state.timing_sample_count += 1
		else:
			_step_fixed(GameTuning.FIXED_DT)


func _step_fixed(dt: float) -> void:
	if state.game_over_active or state.round_over or state.config == null:
		return

	# Wall wave-shake animation clock (simulation-driven, deterministic).
	if state.wall_shake_time_left > 0.0:
		state.wall_shake_time_left = maxf(0.0, state.wall_shake_time_left - dt)
		state.wall_shake_elapsed += dt
		common.request_shake_redraw()

	if _step_death_phase(dt):
		return
	if _step_victory_pending_phase(dt):
		return
	var overlap_sweep_due: bool = _step_active_clocks_and_anger(dt)
	_step_player_and_push_resolution(dt, overlap_sweep_due)
	_step_sliding_blocks(dt)
	_step_enemy_ai(dt)
	_tick_block_visuals(dt)
	_step_regrow_and_hatching(dt)
	_resolve_contacts_and_victory(dt)


func _step_death_phase(dt: float) -> bool:
	if not state.player_dying:
		return false
	state.death_timer -= dt
	if state.player != null:
		state.player.step_sim(dt)
	_tick_block_visuals(dt)
	if state.death_timer <= 0.0 and not state.death_game_over_fired:
		state.death_game_over_fired = true
		_resolve_death_end()
	return true


func _step_victory_pending_phase(dt: float) -> bool:
	if not state.victory_pending:
		return false
	state.victory_wait += dt
	if state.player != null:
		state.player_prev_pos = state.player.pos
		state.player.invuln_timer = maxf(state.player.invuln_timer, 1.0)
		state.player.step_sim(dt)
	for bi in range(state.sliding_blocks.size() - 1, -1, -1):
		if bi < state.sliding_blocks.size():
			block_system._step_sliding_block(state.sliding_blocks[bi], dt)
	_tick_block_visuals(dt)
	common.update_slide_audio()
	if (state.victory_wait >= GameTuning.ROUND_CLEAR_SETTLE_DELAY and state.sliding_blocks.is_empty()) or state.victory_wait >= GameTuning.ROUND_CLEAR_MAX_WAIT:
		_emit_round_cleared()
	return true


func _step_active_clocks_and_anger(dt: float) -> bool:
	state.round_time += dt
	state.anger_roll_clock += dt
	var overlap_sweep_due: bool = state.overlap_sweep_needed
	state.overlap_sweep_needed = false
	# Every second of non-paused level time since the last death, each eligible bee
	# has a flat 1% chance to anger (seeded board.rng; anger_roll_clock resets on hit).
	var elapsed_sec: int = int(floor(state.anger_roll_clock))
	if elapsed_sec > state.anger_last_second:
		state.anger_last_second = elapsed_sec
		for e in state.enemies:
			if combat_system._is_anger_eligible(e) and state.rng.randf() < GameTuning.TIME_ANGER_CHANCE_PER_SECOND:
				combat_system.anger_enemy(e, "time")
	return overlap_sweep_due


func _step_player_and_push_resolution(dt: float, overlap_sweep_due: bool) -> void:
	if state.player != null:
		state.player_prev_pos = state.player.pos
		state.player.step_sim(dt)
	if not state.pushed_blocks.is_empty() or not state.just_finished_pushes.is_empty():
		combat_system._resolve_slow_push_bees()
	elif overlap_sweep_due:
		combat_system._resolve_overlapping_bees()


func _step_sliding_blocks(dt: float) -> void:
	for bi in range(state.sliding_blocks.size() - 1, -1, -1):
		if bi < state.sliding_blocks.size():
			block_system._step_sliding_block(state.sliding_blocks[bi], dt)
	common.update_slide_audio()


func _step_enemy_ai(dt: float) -> void:
	state.compact_enemies()
	for ei in range(state.enemies.size() - 1, -1, -1):
		if ei < state.enemies.size():
			var e: Enemy = state.enemies[ei]
			if is_instance_valid(e) and not e.dead:
				e.step_sim(dt)


func _step_regrow_and_hatching(dt: float) -> void:
	# Block replenishment safety net: never let a wave run out of pushable blocks.
	if state.config.min_blocks > 0 and block_system.count_blocks() < state.config.min_blocks:
		state.regrow_timer -= dt
		if state.regrow_timer <= 0.0:
			state.regrow_timer = state.config.regrow_interval
			block_system.regrow_blocks()

	# Reinforcements: hatch on timer when below max active cap.
	if state.pending_spawn_budget > 0:
		state.spawn_timer -= dt
		if state.spawn_timer <= 0.0:
			if _active_enemy_count() < maxi(1, state.config.max_active_enemies):
				start_reinforcement_now()
				state.spawn_timer = state.config.hatch_interval
			else:
				state.spawn_timer = minf(state.config.hatch_interval, 0.5)


func _resolve_contacts_and_victory(_dt: float) -> void:
	# Running over STUNNED bees squishes them (same reward/VFX as block crush).
	if state.player != null and not state.player_dying and not state.victory_pending:
		combat_system._check_stunned_squish()

	# Player-enemy contact.
	if state.player != null and not state.player.dying and state.player.invuln_timer <= 0.0:
		for e in state.enemies:
			if is_instance_valid(e) and not e.dead and e.is_hostile():
				if Vector2(state.player.pos).distance_to(e.pos) < GameTuning.PLAYER_HIT_RADIUS:
					combat_system._handle_player_hit()
					break

	# Victory check: no active enemies AND no pending reserves remaining.
	if not state.victory_pending and not state.player_dying and not state.round_over:
		if state.enemies_remaining() == 0:
			state.victory_pending = true
			state.victory_wait = 0.0
			if state.player != null:
				state.player.invuln_timer = maxf(state.player.invuln_timer, GameTuning.ROUND_CLEAR_MAX_WAIT + 2.0)
			common.emit_telemetry("victory_pending", {})


func _tick_block_visuals(dt: float) -> void:
	var active := state.active_visual_blocks
	var i := active.size() - 1
	while i >= 0:
		var b: Block = active[i]
		if not is_instance_valid(b) or b.destroyed or not b.tick_visual(dt):
			active.remove_at(i)
		i -= 1


func _active_enemy_count() -> int:
	state.compact_enemies()
	return state.enemies.size()


func start_reinforcement_now() -> bool:
	if state.config == null or state.round_over or state.victory_pending or state.game_over_active:
		return false
	if state.pending_spawn_budget <= 0:
		return false
	var info := common.spawning.pick_spawn_cell()
	var sc: Vector2i = info["cell"] as Vector2i
	if sc == Vector2i(-1, -1):
		return false
	var blk = info["block"]
	if blk != null and is_instance_valid(blk):
		blk.hatch_locked = true
		blk.hatch_progress = 0.0
		blk.mark_visual_active()
		blk.mark_visual_dirty()
	state.pending_spawn_budget -= 1
	var e := common.factory.spawn_enemy(common.host_node(), state, sc, state.config.spawn_telegraph_duration, blk)
	state.spawn_timer = state.config.hatch_interval
	common.play_sfx(SfxCatalog.Event.HATCH)
	if state.effects_enabled and services != null:
		common.spawn_telegraph_ring(common.tile_to_world(sc), state.cell_size * 0.5, GamePalette.COLOR_HUD_GOLD, 0.6)
	common.emit_telemetry("hatch_start", {"cell": [sc.x, sc.y], "pending_left": state.pending_spawn_budget})
	common.notify_readout_changed()
	return e != null


func _resolve_death_end() -> void:
	if common.get_gm_lives() <= 0:
		state.round_time = 0.0  # Ending the game on game over leaves the timer at 0.
		state.game_over_active = true
		common.update_slide_audio()
		if services != null:
			services.game_over()
		common.events.game_over_triggered.emit()
		common.emit_telemetry("game_over", {})
		return
	_respawn_after_hit()


func _respawn_after_hit() -> void:
	# Respawn resets the shared hive anger/madness.
	state.just_finished_pushes.clear()
	state.clear_hive_anger()
	var safe := state.player_spawn
	if state.is_wall(safe):
		safe = common.spawning.find_reachable_floor_cell(false)
		if safe == Vector2i(-1, -1):
			safe = state.player_spawn
	elif state.has_block_at(safe):
		if state.has_block_at(safe) and (state.blocks[safe] as Block).spec != null and (state.blocks[safe] as Block).spec.respawn_clearable:
			block_system._destroy_block_entity(state.blocks[safe], "respawn_clear")  # intentional instant safety clear
		if state.has_block_at(safe):
			safe = common.spawning.nearest_walkable_cell(safe)

	# Clear any enemy currently sitting on the respawn point by relocating/resetting.
	if state.config.reset_enemies_on_respawn:
		var used_cells: Dictionary = {safe: true}
		for e in state.enemies:
			if not is_instance_valid(e) or e.dead:
				continue
			var target = e.home_cell
			if not state.can_enemy_enter(target) or used_cells.has(target) or Vector2(target).distance_to(Vector2(safe)) < 1.5:
				target = common.spawning.nearest_free_enemy_cell(target if state.is_in_bounds(target) else safe, used_cells, safe)
			used_cells[target] = true
			e.reset_to_spawn(target, minf(0.8, state.config.spawn_telegraph_duration))
	else:
		for e in state.enemies:
			if is_instance_valid(e) and not e.dead:
				if Vector2(e.pos).distance_to(Vector2(safe)) <= GameTuning.RESPAWN_STUN_RADIUS:
					e.apply_stun(GameTuning.RESPAWN_STUN_DURATION, true)

	# Top up grace invulnerability.
	state.player.reset_for_spawn(safe, state.config.spawn_invuln_duration)
	state.player_dying = false
	state.death_timer = 0.0
	state.spawn_timer = maxf(state.spawn_timer, 1.0)
	common.navigation.dirty = true
	common.update_slide_audio()
	if state.effects_enabled and services != null:
		common.spawn_diamond_burst(common.tile_to_world(safe))
	common.events.player_respawned.emit()
	common.emit_telemetry("player_respawned", {"lives": common.get_gm_lives()})


func _emit_round_cleared() -> void:
	if state.round_over:
		return
	state.round_over = true
	common.update_slide_audio()

	var clear_bonus := state.config.round_clear_base_bonus
	var raw_time_bonus := maxi(0, int(state.config.par_time_seconds - state.round_time)) * state.config.time_bonus_per_second
	@warning_ignore("integer_division")
	var time_bonus := (raw_time_bonus / 10) * 10
	var total_bonus := clear_bonus + time_bonus

	var score_before := services.get_score() if services != null else 0
	if total_bonus > 0:
		common.add_score(total_bonus)

	var summary := {
		"round": state.config.round_number,
		"round_name": state.config.display_name,
		"round_time": state.round_time,
		"enemies_crushed": state.round_enemies_crushed,
		"quota": state.quota_total,
		"crush_points": state.round_crush_points,
		"shatter_points": state.round_shatter_points,
		"diamond_points": state.round_diamond_points,
		"diamond_bonuses": state.round_diamond_bonuses,
		"best_chain": state.round_best_chain,
		"blocks_shattered": state.round_blocks_shattered,
		"clear_bonus": clear_bonus,
		"time_bonus": time_bonus,
		"total_bonus": total_bonus,
		"score_before_bonus": score_before,
		"score_after_bonus": score_before + total_bonus if services != null else total_bonus,
	}
	if services != null:
		services.round_clear(summary)
	common.events.round_cleared.emit(summary)
	common.emit_telemetry("round_cleared", {"round": state.config.round_number, "total_bonus": total_bonus})
