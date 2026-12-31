class_name BlockSystem
extends RefCounted

## Block motion/impact system operating on typed MatchState via BoardCommon.
## Owns stationary/sliding/pushed membership through MatchState helpers and
## calls its one-way combat peer explicitly.

var common: BoardCommon = null
var combat_system: CombatSystem = null

var state: MatchState:
	get:
		return common.state if common != null else null

var services: GameServices:
	get:
		return common.legacy_services() if common != null else null


func configure(p_common: BoardCommon, p_combat: CombatSystem) -> void:
	common = p_common
	combat_system = p_combat


func spawn_block_at(cell_pos: Vector2i, kind: int, is_hatch: bool) -> Block:
	var spawned := common.factory.spawn_block(common.host_node(), state, cell_pos, kind, state.config.block_durability, is_hatch)
	if spawned != null:
		common.notify_readout_changed()
	return spawned


func count_diamond_blocks() -> int:
	return state.diamond_count


func count_blocks() -> int:
	return state.block_count


## Block regrowth: spawns fresh BLOCKs on safe open floor cells when pushable
## blocks run low (keeps every wave winnable). Returns count spawned.


func regrow_blocks(max_count: int = 4) -> int:
	if state.config == null or state.config.min_blocks <= 0:
		return 0
	var deficit := mini(max_count, state.config.min_blocks - count_blocks())
	if deficit <= 0:
		return 0
	# Interior lane positions first (most useful tactical position), perimeter edges as fallback.
	var interior_candidates: Array[Vector2i] = []
	var edge_candidates: Array[Vector2i] = []
	for y in range(1, state.height - 1):
		for x in range(1, state.width - 1):
			var c := Vector2i(x, y)
			var depth := mini(mini(x, state.width - 1 - x), mini(y, state.height - 1 - y))
			if depth >= 2:
				interior_candidates.append(c)
			else:
				edge_candidates.append(c)
	interior_candidates = common.spawning.shuffled_vec2i(interior_candidates)
	edge_candidates = common.spawning.shuffled_vec2i(edge_candidates)

	var spawned := 0
	# Pass 1: interior cells with at least 2 non-block orthogonal neighbors (clean shooting lanes).
	spawned = _grow_from_candidates(interior_candidates, deficit, spawned)
	# Pass 2 (fallback only): edge / hatch pads with at least 2 open neighbors.
	if spawned < deficit:
		spawned = _grow_from_candidates(edge_candidates, deficit, spawned)
	if spawned > 0:
		common.navigation.dirty = true
		common.play_sfx(SfxCatalog.Event.CRACK, -7.0, 1.25)
		common.emit_telemetry("blocks_regrown", {"count": spawned})
		common.notify_readout_changed()
	return spawned


func _grow_from_candidates(candidates: Array[Vector2i], deficit: int, spawned_so_far: int) -> int:
	var spawned := spawned_so_far
	for c in candidates:
		if spawned >= deficit:
			break
		if not _can_grow_block_at(c, 2):
			continue
		if _spawn_regrown_block(c):
			spawned += 1
	return spawned


func _spawn_regrown_block(c: Vector2i) -> bool:
	var b := spawn_block_at(c, Block.Kind.BLOCK, state.hatch_cells.has(c))
	if b != null:
		b.hatch_progress = 0.0
		state.overlap_sweep_needed = true
		common.spawn_puff_at_cell(c, GamePalette.COLOR_BLOCK_SHARD)
		return true
	return false


func _can_grow_block_at(c: Vector2i, min_open_neighbors: int = 2) -> bool:
	if not state.is_walkable_for_player(c):
		return false
	if state.player != null and Vector2(state.player.pos).distance_to(Vector2(c)) < 1.6:
		return false
	var open_adj := 0
	for d in GameTuning.DIRS:
		var nc := c + d
		if state.is_in_bounds(nc) and not state.is_wall(nc) and not state.has_block_at(nc):
			open_adj += 1
	if open_adj < min_open_neighbors:
		return false
	for e in state.enemies:
		if is_instance_valid(e) and not e.dead and Vector2(e.pos).distance_to(Vector2(c)) < 1.1:
			return false
	return true


# ---------------------------------------------------------------------------
# Shove, slide, impact & shatter mechanics
# ---------------------------------------------------------------------------

## Peck block at `target` in orthogonal direction `dir`.
## Returns one of: "slid", "shattered", "cracked", "anchored_bump", "hatch_locked", "no_block", "invalid".


func shove_block_at(target: Vector2i, dir: Vector2i) -> String:
	return peck_block_at(target, dir)  ## Legacy alias.


## Diamond blocks may NEVER be slow-pushed (walking into one just bumps it);
## only normal BLOCKs can be slow-pushed. Diamonds are moved solely by pecking.


func is_slow_pushable_block(b: Block) -> bool:
	if b == null or not is_instance_valid(b) or b.destroyed or b.hatch_locked:
		return false
	return b.spec.slow_pushable if b.spec != null else b.kind == Block.Kind.BLOCK


## Any block a peck can send flying (normal blocks and diamonds in every mode).


func is_peckable_block(b: Block) -> bool:
	if b == null or not is_instance_valid(b) or b.destroyed or b.hatch_locked:
		return false
	return b.spec.peckable if b.spec != null else (b.kind == Block.Kind.BLOCK or b.kind == Block.Kind.DIAMOND)


## Can `target` block be slowly pushed one cell in `dir` into an open corridor cell?


func can_slow_push_block(target: Vector2i, dir: Vector2i) -> bool:
	if state.config == null or absi(dir.x) + absi(dir.y) != 1:
		return false
	if not state.has_block_at(target):
		return false
	var b: Block = state.blocks[target]
	if not is_slow_pushable_block(b):
		return false  ## Diamonds (and hatch-locked blocks) can never be slow-pushed.
	var beyond := target + dir
	if not state.is_in_bounds(beyond) or state.is_wall(beyond) or state.has_block_at(beyond):
		return false
	if state.is_sliding_at(beyond) or state.is_pushed_block_near(beyond):
		return false
	# Bees in `beyond` do not block slow push: pushing into a bee shoves it back (or squishes it).
	return true


## Removes block from stationary map and starts continuous slow-push tracking.


func begin_slow_push(b: Block, dir: Vector2i) -> void:
	if b == null or b.destroyed or (b.spec != null and not b.spec.slow_pushable):
		return  ## Diamonds may not be pushed — they can only be pecked flying.
	state.stationary_remove(b.cell)
	state.push_track(b)
	b.state = Block.BlockState.PUSHING
	b.push_dir = dir
	b.hatch_locked = false
	b.hatch_progress = 0.0
	b.z_index = 8
	b.mark_visual_dirty()
	common.navigation.dirty = true
	common.notify_readout_changed()
	common.play_sfx(SfxCatalog.Event.RUSTLE, -11.0, 0.95)  ## Short faint scrape at push start (no end sound).


func finish_slow_push(b: Block, target_cell: Vector2i) -> void:
	state.push_untrack(b)
	if b == null or b.destroyed:
		return
	var press_dir := b.push_dir
	b.state = Block.BlockState.STATIONARY
	b.slide_dir = Vector2i.ZERO
	b.push_dir = Vector2i.ZERO
	b.frac = 0.0
	b.crush_chain = 0
	if not state.is_in_bounds(target_cell) or state.is_wall(target_cell) or state.has_block_at(target_cell):
		var alt := common.spawning.nearest_free_block_cell(target_cell)
		if alt != Vector2i(-1, -1):
			target_cell = alt
	b.cell = target_cell
	b.pos = Vector2(target_cell)
	state.stationary_insert(b)
	b.z_index = 5
	b.position = common.pos_cells_to_local(b.pos)
	b.mark_visual_dirty()
	common.navigation.dirty = true
	common.notify_readout_changed()
	if press_dir != Vector2i.ZERO:
		state.just_finished_pushes.append({"block": b, "dir": press_dir})
	state.overlap_sweep_needed = true
	# Landing: silent unless the settled block presses against a rock/wall ahead.
	if press_dir != Vector2i.ZERO:
		var ahead := target_cell + press_dir
		if not state.is_in_bounds(ahead) or state.is_wall(ahead) or state.has_block_at(ahead):
			common.play_sfx(SfxCatalog.Event.BUMP, -10.0, 0.95)
			common.emit_telemetry("block_landed_bump", {"cell": [target_cell.x, target_cell.y]})


func peck_block_at(target: Vector2i, dir: Vector2i) -> String:
	if state.config == null or absi(dir.x) + absi(dir.y) != 1:
		return "invalid"
	if not state.has_block_at(target):
		return "no_block"
	var b: Block = state.blocks[target]

	if b.hatch_locked:
		b.trigger_recoil(Vector2(dir))
		common.play_sfx(SfxCatalog.Event.CLINK, -3.0, 0.8)
		return "hatch_locked"

	var beyond := target + dir
	var wall_backed := (not state.is_in_bounds(beyond)) or state.is_wall(beyond)
	var backed := wall_backed or state.has_block_at(beyond)

	if (b.spec.impact_class == BlockSpec.ImpactClass.STANDARD) if b.spec != null else b.kind == Block.Kind.BLOCK:
		if backed:
			var breaks := b.apply_crack_damage(state.config.get_blocked_peck_damage())
			b.trigger_recoil(Vector2(dir))
			if breaks:
				_destroy_block_entity(b, "backed_crush")
			else:
				common.play_sfx(SfxCatalog.Event.CRACK)
				common.request_shake(GameTuning.SHAKE_WALL_SHATTER * 0.6)
				b.mark_visual_dirty()
				common.emit_telemetry("block_cracked", {"cell": [b.cell.x, b.cell.y], "damage": b.damage})
			# Pecking a block backed against the map's WALL kicks the wall itself:
			# every bee next to a wall anywhere is stunned, period (see trigger_wall_vibration).
			if wall_backed:
				combat_system.trigger_wall_vibration(beyond)
			return "shattered" if breaks else "cracked"
		_launch_block_slide(b, dir)
		return "slid"

	# Diamond block rules: diamonds may not be slow-pushed, but a peck sends
	# them flying down an open lane in EVERY mode. A backed diamond has nowhere
	# to fly: HIGH_VALUE_SHATTER shatters for bonus points; all other modes
	# give an indestructible bump (clink + recoil, no wall-stun).
	if not backed:
		_launch_block_slide(b, dir)
		return "slid"
	if state.config.diamond_behavior == LevelConfig.DiamondBehavior.HIGH_VALUE_SHATTER:
		_destroy_block_entity(b, "diamond_bonus")
		return "shattered"

	# Backed indestructible diamond: metallic clink + recoil (no wall-stun).
	b.trigger_recoil(Vector2(dir))
	common.play_sfx(SfxCatalog.Event.CLINK)
	common.request_shake(GameTuning.SHAKE_WALL_SHATTER * 0.45)
	if state.effects_enabled:
		if state.effects_enabled and services != null:
			services.spawn_sparkle_puff(common.tile_to_world(target), GamePalette.COLOR_GOLD_SHARD)
	common.emit_telemetry("diamond_bump", {"cell": [target.x, target.y]})
	return "anchored_bump"


func _launch_block_slide(b: Block, dir: Vector2i) -> void:
	var start_cell := b.cell
	state.stationary_remove(start_cell)
	state.push_untrack(b)
	b.hatch_locked = false
	b.hatch_progress = 0.0
	state.slide_append(b)
	b.start_slide(dir, state.config.get_slide_speed())
	b.position = common.pos_cells_to_local(b.pos)
	b.z_index = 8
	common.navigation.dirty = true
	common.play_sfx(SfxCatalog.Event.PUSH)
	common.request_shake(1.6)
	common.events.block_slid.emit(start_cell, dir)
	common.emit_telemetry("block_slid", {"from": [start_cell.x, start_cell.y], "dir": [dir.x, dir.y]})
	common.notify_readout_changed()


func _classify_slide_target(next_cell: Vector2i) -> int:
	## 0 = free for block center, 1 = wall/edge, 2 = stationary block, 4 = soft (player / spawning).
	if not state.is_in_bounds(next_cell) or state.is_wall(next_cell):
		return 1
	if state.has_block_at(next_cell):
		return 2
	# Soft obstacles prevent a block from settling on top of the player or a telegraphing critter.
	if state.player != null and not state.player.dying and not state.player.dead:
		if Vector2(state.player.pos).distance_to(Vector2(next_cell)) < 0.52:
			return 4
	for e in state.enemies:
		if is_instance_valid(e) and not e.dead and e.state == Enemy.State.SPAWNING:
			if Vector2(e.pos).distance_to(Vector2(next_cell)) < 0.52:
				return 4
	return 0


func _step_sliding_block(b: Block, dt: float) -> void:
	if b == null or b.destroyed or b.state != Block.BlockState.SLIDING:
		return
	var dir := b.slide_dir
	var dv := Vector2(dir)
	var budget := b.slide_speed * dt
	var guard := 0

	while budget > 0.00001 and guard < 8 and not b.destroyed and b.state == Block.BlockState.SLIDING:
		guard += 1
		var next_cell: Vector2i = b.cell + dir
		var obstacle := _classify_slide_target(next_cell)

		if obstacle != 0:
			# Cannot advance block center into blocked cell — settle on b.cell.
			var stop_pos := Vector2(b.cell)
			combat_system._sweep_crush_enemies(b, b.pos, stop_pos)
			if b.destroyed:
				return
			b.pos = stop_pos
			b.frac = 0.0
			_on_slide_impact(b, next_cell, obstacle)
			return

		var avail := 1.0 - b.frac
		var move_f := minf(budget, avail)
		var seg_end := Vector2(b.cell) + dv * (b.frac + move_f)
		var killed_now := combat_system._sweep_crush_enemies(b, b.pos, seg_end)
		b.pos = seg_end
		b.frac += move_f
		budget -= move_f
		b.position = common.pos_cells_to_local(b.pos)

		if killed_now > 0 and state.config.slide_stops_on_enemy:
			_settle_block_at(b, b.cell, true)
			return

		if b.frac >= 0.999999:
			b.cell = next_cell
			b.frac = 0.0
			b.pos = Vector2(b.cell)
			b.position = common.pos_cells_to_local(b.pos)


func _on_slide_impact(b: Block, next_cell: Vector2i, obstacle: int) -> void:
	if b.destroyed:
		return
	match obstacle:
		4:
			# Soft obstacle (player or hatching critter): stop cleanly without breaking anything.
			_settle_block_at(b, b.cell, true)
			b.trigger_recoil(Vector2(b.slide_dir if b.slide_dir != Vector2i.ZERO else Vector2i.RIGHT))
			common.play_sfx(SfxCatalog.Event.BUMP, -5.0, 1.1)
		1:
			# WALL / boundary impact.
			if state.config.shatter_on_wall_impact:
				_destroy_block_entity(b, "wall_impact")
			else:
				_settle_block_at(b, b.cell, true)
				b.trigger_recoil(Vector2(b.slide_dir if b.slide_dir != Vector2i.ZERO else Vector2i.RIGHT))
				common.play_sfx(SfxCatalog.Event.BUMP, -3.0, 0.85)
		2:
			if not state.has_block_at(next_cell):
				_settle_block_at(b, b.cell, true)
				return
			var other: Block = state.blocks[next_cell]
			var dir_v := Vector2(b.slide_dir)
			var other_standard: bool = (other.spec.impact_class == BlockSpec.ImpactClass.STANDARD) if other.spec != null else other.kind == Block.Kind.BLOCK
			var other_diamond_family: bool = (other.spec.diamond_rule_member) if other.spec != null else other.kind == Block.Kind.DIAMOND
			var impact_shatterable: bool = other_standard or (other_diamond_family and (state.config.diamond_behavior == LevelConfig.DiamondBehavior.HIGH_VALUE_SHATTER))
			if impact_shatterable and _handle_mutual_or_far_shatter_mode(b, other):
				return
			if (other.spec.impact_class == BlockSpec.ImpactClass.DIAMOND) if other.spec != null else other.kind == Block.Kind.DIAMOND:
				if state.config.diamond_behavior == LevelConfig.DiamondBehavior.HIGH_VALUE_SHATTER:
					# STOP mode (shatter modes handled above).
					other.trigger_recoil(dir_v)
					common.play_sfx(SfxCatalog.Event.CLINK)
					_settle_block_at(b, b.cell, true)
				else:
					# Indestructible diamond blocks stop sliding blocks!
					other.trigger_recoil(dir_v)
					common.play_sfx(SfxCatalog.Event.CLINK)
					_settle_block_at(b, b.cell, true)
					if state.effects_enabled and services != null:
						common.spawn_sparkle_puff(common.tile_to_world(next_cell), GamePalette.COLOR_GOLD_SHARD)
			else:
				# Stationary BLOCK impact in STOP mode (shatter modes handled above).
				if state.config.crack_blocks_on_impact:
					var br := other.apply_crack_damage(GameTuning.SLIDE_IMPACT_GRAZE_DAMAGE)  ## Impact graze.
					if br:
						_destroy_block_entity(other, "block_impact_cracked")
					else:
						other.mark_visual_dirty()
						common.play_sfx(SfxCatalog.Event.CRACK)
				other.trigger_recoil(dir_v)
				common.play_sfx(SfxCatalog.Event.BUMP, NAN, 0.9)
				_settle_block_at(b, b.cell, true)


func _handle_mutual_or_far_shatter_mode(b: Block, other: Block) -> bool:
	match state.config.block_impact_mode:
		LevelConfig.BlockImpactMode.SHATTER_HIT_AND_STOP:
			_destroy_block_entity(other, "block_impact")
			_settle_block_at(b, b.cell, true)
			return true
		LevelConfig.BlockImpactMode.BOTH_SHATTER:
			_destroy_block_entity(other, "mutual_impact")
			_destroy_block_entity(b, "mutual_impact")
			return true
	return false


func _settle_block_at(b: Block, stop_cell: Vector2i, evaluate_diamond: bool) -> void:
	if b.destroyed:
		return
	b.crush_chain = 0
	b.state = Block.BlockState.STATIONARY
	b.cell = stop_cell
	b.pos = Vector2(stop_cell)
	b.frac = 0.0
	b.slide_dir = Vector2i.ZERO
	state.slide_untrack(b)
	if state.has_block_at(stop_cell):
		# Extremely defensive: if occupied unexpectedly, nudge to nearest free cell.
		var alt := common.spawning.nearest_free_block_cell(stop_cell)
		if alt != Vector2i(-1, -1):
			stop_cell = alt
		b.cell = stop_cell
		b.pos = Vector2(stop_cell)
	state.stationary_insert(b)
	b.z_index = 5
	b.position = common.pos_cells_to_local(b.pos)
	b.mark_visual_dirty()
	common.navigation.dirty = true
	if (b.spec != null and b.spec.diamond_rule_member) and state.config.diamond_behavior == LevelConfig.DiamondBehavior.SLIDE_AND_ALIGN_BONUS and evaluate_diamond:
		_check_diamond_alignment(b)
	state.overlap_sweep_needed = true
	common.notify_readout_changed()


## Occupancy-aware fallback cell search; returns Vector2i(-1, -1) when none is free.


func _destroy_block_entity(b: Block, cause: String) -> void:
	if b == null or b.destroyed:
		return
	var bcell := b.cell
	var kind := b.kind
	state.stationary_remove_if_matches(bcell, b)
	state.slide_untrack(b)
	state.push_untrack(b)
	b.destroyed = true
	b.state = Block.BlockState.SHATTERED
	b.hatch_locked = false
	b.visible = false
	state.unregister_block(kind)
	state.unmark_visual_active(b)

	var world_p := common.tile_to_world(bcell)
	var is_player_shatter := cause in ["backed_crush", "diamond_bonus"]
	# hatch_burst and respawn_clear are deliberate instant safety clears (they free a
	# telegraph cell or player spawn); they bypass the normalized damage model on purpose.
	if cause not in ["enemy_dig", "hatch_burst", "respawn_clear"] and (b.spec.counts_shatter_stat if b.spec != null else kind == Block.Kind.BLOCK):
		state.round_blocks_shattered += 1

	if (b.spec.impact_class == BlockSpec.ImpactClass.STANDARD) if b.spec != null else kind == Block.Kind.BLOCK:
		if state.config.shatter_block_points > 0 and is_player_shatter:
			state.round_shatter_points += state.config.shatter_block_points
			common.award_score(state.config.shatter_block_points, "shatter", world_p)
		if state.effects_enabled and services != null:
			common.spawn_block_shatter(world_p, true)
		common.play_sfx(SfxCatalog.Event.SHATTER)
		common.request_shake(GameTuning.SHAKE_WALL_SHATTER)
	else:
		# Destructible HIGH_VALUE_SHATTER diamond.
		if state.config.diamond_behavior == LevelConfig.DiamondBehavior.HIGH_VALUE_SHATTER:
			var pts := state.config.diamond_shatter_points
			state.round_diamond_points += pts
			common.add_score(pts)
			if state.effects_enabled and services != null:
				common.spawn_diamond_burst(world_p)
				common.spawn_score_text(world_p, "DIAMOND +%d" % pts, GamePalette.COLOR_GOLD_SHARD, 22)
			common.play_sfx(SfxCatalog.Event.DIAMOND)
			common.request_shake(GameTuning.SHAKE_DIAMOND)
			common.events.diamond_bonus.emit(pts, world_p)
			common.events.score_event.emit(pts, "diamond", world_p)

	common.retire_node(b)
	common.navigation.dirty = true
	common.events.block_shattered.emit(bcell, cause)
	common.emit_telemetry("block_shatter", {"cell": [bcell.x, bcell.y], "cause": cause})
	common.notify_readout_changed()


func shatter_block_at(cell_pos: Vector2i, cause: String = "backed_crush", _award_points: bool = true) -> bool:
	if not state.has_block_at(cell_pos):
		return false
	var b: Block = state.blocks[cell_pos]
	if ((b.spec.impact_class == BlockSpec.ImpactClass.DIAMOND) if b.spec != null else b.kind == Block.Kind.DIAMOND) and state.config.diamond_behavior != LevelConfig.DiamondBehavior.HIGH_VALUE_SHATTER:
		return false
	_destroy_block_entity(b, cause)
	return true


# ---------------------------------------------------------------------------
# Diamond alignment bonus
# ---------------------------------------------------------------------------


func _check_diamond_alignment(anchor: Block) -> void:
	if state.diamond_bonus_awarded:
		return  ## Align-3 bonus pays out only once per level.
	var c := anchor.cell
	var qualifying_runs: Array = []
	for axis_dir in [Vector2i.RIGHT, Vector2i.DOWN]:
		var start_c := c
		while state.is_diamond_cell(start_c - axis_dir):
			start_c -= axis_dir
		var run_cells: Array[Vector2i] = []
		var p := start_c
		while state.is_diamond_cell(p):
			run_cells.append(p)
			p += axis_dir
		if run_cells.size() >= maxi(2, state.config.diamond_align_count):
			qualifying_runs.append(run_cells)

	if qualifying_runs.is_empty():
		return
	state.diamond_bonus_awarded = true

	var total_pts := 0
	for run_arr in qualifying_runs:
		var cells_in_run: Array = run_arr
		total_pts += state.config.diamond_align_points
		state.round_diamond_bonuses += 1
		for dc in cells_in_run:
			if state.effects_enabled and services != null:
				common.spawn_diamond_burst(common.tile_to_world(dc))

	state.round_diamond_points += total_pts
	common.add_score(total_pts)
	if services != null:
		services.record_diamond_bonus()
		if services.game_manager != null and services.game_manager.has_signal("diamond_bonus_awarded"):
			services.game_manager.emit_signal("diamond_bonus_awarded", total_pts)

	# Classic Pengo diamond reward: stuns every active critter on the board.
	combat_system.stun_enemies_around(c, 99, state.config.diamond_align_stun_duration, true)
	common.play_sfx(SfxCatalog.Event.DIAMOND)
	common.request_shake(GameTuning.SHAKE_DIAMOND)
	if services != null:
		services.request_hit_stop(0.06)
	var center_world := common.tile_to_world(c)
	if state.effects_enabled and services != null:
		common.spawn_score_text(center_world, "DIAMOND BONUS! +%d" % total_pts, GamePalette.COLOR_GOLD_SHARD, 26)
	common.events.diamond_bonus.emit(total_pts, center_world)
	common.events.score_event.emit(total_pts, "diamond", center_world)
	common.emit_telemetry("diamond_alignment", {"points": total_pts, "lines": qualifying_runs.size()})
	common.notify_readout_changed()
