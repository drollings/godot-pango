class_name BlockSystem
extends GameSystemBase

## Extracted from GridBoard; operates on typed MatchState and collaborators.
## Host is used only for public Node2D transform/redraw needs.

func _spawn_block_node(cell_pos: Vector2i, kind: int, is_hatch: bool) -> Block:
	var spawned := factory.spawn_block(host, state, cell_pos, kind, config.block_durability, is_hatch)
	if spawned != null:
		_notify_readout_changed()
	return spawned


func count_diamond_blocks() -> int:
	return state.diamond_count


func count_blocks() -> int:
	return state.block_count

## Block regrowth: spawns fresh BLOCKs on safe open floor cells when pushable
## blocks run low (keeps every wave winnable). Returns count spawned.

func regrow_blocks(max_count: int = 4) -> int:
	if config == null or config.min_blocks <= 0:
		return 0
	var deficit := mini(max_count, config.min_blocks - count_blocks())
	if deficit <= 0:
		return 0
	# Interior lane positions first (most useful tactical position), perimeter edges as fallback.
	var interior_candidates: Array[Vector2i] = []
	var edge_candidates: Array[Vector2i] = []
	for y in range(1, height - 1):
		for x in range(1, width - 1):
			var c := Vector2i(x, y)
			var depth := mini(mini(x, width - 1 - x), mini(y, height - 1 - y))
			if depth >= 2:
				interior_candidates.append(c)
			else:
				edge_candidates.append(c)
	interior_candidates = _shuffled_vec2i(interior_candidates)
	edge_candidates = _shuffled_vec2i(edge_candidates)

	var spawned := 0
	# Pass 1: interior cells with at least 3 non-block orthogonal neighbors (clean shooting lanes).
	for c in interior_candidates:
		if spawned >= deficit:
			break
		if not _can_grow_block_at(c, 2):
			continue
		if _spawn_regrown_block(c):
			spawned += 1
	# Pass 2 (fallback only): edge / hatch pads with at least 2 open neighbors.
	if spawned < deficit:
		for c in edge_candidates:
			if spawned >= deficit:
				break
			if not _can_grow_block_at(c, 2):
				continue
			if _spawn_regrown_block(c):
				spawned += 1
	if spawned > 0:
		_bfs_dirty = true
		_play_sfx("CRACK", {"volume_db": -7.0, "pitch": 1.25})
		_emit_telemetry("blocks_regrown", {"count": spawned})
		_notify_readout_changed()
	return spawned


func _spawn_regrown_block(c: Vector2i) -> bool:
	var b := _spawn_block_node(c, Block.Kind.BLOCK, hatch_cells.has(c))
	if b != null:
		b.hatch_progress = 0.0
		state.overlap_sweep_needed = true
		spawn_puff_at_cell(c, GameConfig.COLOR_BLOCK_SHARD)
		return true
	return false


func _can_grow_block_at(c: Vector2i, min_open_neighbors: int = 2) -> bool:
	if not is_walkable_for_player(c):
		return false
	if player != null and Vector2(player.pos).distance_to(Vector2(c)) < 1.6:
		return false
	var open_adj := 0
	for d in GameConfig.DIRS:
		var nc := c + d
		if is_in_bounds(nc) and not is_wall(nc) and not has_block_at(nc):
			open_adj += 1
	if open_adj < min_open_neighbors:
		return false
	for e in enemies:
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
	return b.kind == Block.Kind.BLOCK

## Any block a peck can send flying (normal blocks and diamonds in every mode).

func is_peckable_block(b: Block) -> bool:
	if b == null or not is_instance_valid(b) or b.destroyed or b.hatch_locked:
		return false
	return b.kind == Block.Kind.BLOCK or b.kind == Block.Kind.DIAMOND

## Can `target` block be slowly pushed one cell in `dir` into an open corridor cell?

func can_slow_push_block(target: Vector2i, dir: Vector2i) -> bool:
	if config == null or absi(dir.x) + absi(dir.y) != 1:
		return false
	if not has_block_at(target):
		return false
	var b: Block = blocks[target]
	if not is_slow_pushable_block(b):
		return false  ## Diamonds (and hatch-locked blocks) can never be slow-pushed.
	var beyond := target + dir
	if not is_in_bounds(beyond) or is_wall(beyond) or has_block_at(beyond):
		return false
	if is_sliding_at(beyond) or is_pushed_block_near(beyond):
		return false
	# Bees in `beyond` do not block slow push: pushing into a bee shoves it back (or squishes it).
	return true

## Removes block from stationary map and starts continuous slow-push tracking.

func begin_slow_push(b: Block, dir: Vector2i) -> void:
	if b == null or b.destroyed or b.kind == Block.Kind.DIAMOND:
		return  ## Diamonds may not be pushed — they can only be pecked flying.
	blocks.erase(b.cell)
	if not pushed_blocks.has(b):
		pushed_blocks.append(b)
	b.state = Block.BlockState.PUSHING
	b.push_dir = dir
	b.hatch_locked = false
	b.hatch_progress = 0.0
	b.z_index = 8
	b.mark_visual_dirty()
	_bfs_dirty = true
	_notify_readout_changed()
	_play_sfx("RUSTLE", {"volume_db": -11.0, "pitch": 0.95})  ## Short faint scrape at push start (no end sound).


func finish_slow_push(b: Block, target_cell: Vector2i) -> void:
	pushed_blocks.erase(b)
	if b == null or b.destroyed:
		return
	var press_dir := b.push_dir
	b.state = Block.BlockState.STATIONARY
	b.slide_dir = Vector2i.ZERO
	b.push_dir = Vector2i.ZERO
	b.frac = 0.0
	b.crush_chain = 0
	if not is_in_bounds(target_cell) or is_wall(target_cell) or has_block_at(target_cell):
		var alt := _nearest_free_block_cell(target_cell)
		if alt != Vector2i(-1, -1):
			target_cell = alt
	b.cell = target_cell
	b.pos = Vector2(target_cell)
	blocks[target_cell] = b
	b.z_index = 5
	b.position = pos_cells_to_local(b.pos)
	b.mark_visual_dirty()
	_bfs_dirty = true
	_notify_readout_changed()
	if press_dir != Vector2i.ZERO:
		_just_finished_pushes.append({"block": b, "dir": press_dir})
	state.overlap_sweep_needed = true
	# Landing: silent unless the settled block presses against a rock/wall ahead.
	if press_dir != Vector2i.ZERO:
		var ahead := target_cell + press_dir
		if not is_in_bounds(ahead) or is_wall(ahead) or has_block_at(ahead):
			_play_sfx("BUMP", {"volume_db": -10.0, "pitch": 0.95})
			_emit_telemetry("block_landed_bump", {"cell": [target_cell.x, target_cell.y]})


func peck_block_at(target: Vector2i, dir: Vector2i) -> String:
	if config == null or absi(dir.x) + absi(dir.y) != 1:
		return "invalid"
	if not has_block_at(target):
		return "no_block"
	var b: Block = blocks[target]

	if b.hatch_locked:
		b.trigger_recoil(Vector2(dir))
		_play_sfx("CLINK", {"volume_db": -3.0, "pitch": 0.8})
		return "hatch_locked"

	var beyond := target + dir
	var wall_backed := (not is_in_bounds(beyond)) or is_wall(beyond)
	var backed := wall_backed or has_block_at(beyond)

	if b.kind == Block.Kind.BLOCK:
		if backed:
			var breaks := b.apply_crack_damage(config.get_blocked_peck_damage())
			b.trigger_recoil(Vector2(dir))
			if breaks:
				_destroy_block_entity(b, "backed_crush")
			else:
				_play_sfx("CRACK")
				_request_shake(GameConfig.SHAKE_WALL_SHATTER * 0.6)
				b.mark_visual_dirty()
				_emit_telemetry("block_cracked", {"cell": [b.cell.x, b.cell.y], "damage": b.damage})
			# Pecking a block backed against the map's WALL kicks the wall itself:
			# every bee next to a wall anywhere is stunned, period (see trigger_wall_vibration).
			if wall_backed:
				trigger_wall_vibration(beyond)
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
	if config.diamond_behavior == LevelConfig.DiamondBehavior.HIGH_VALUE_SHATTER:
		_destroy_block_entity(b, "diamond_bonus")
		return "shattered"

	# Backed indestructible diamond: metallic clink + recoil (no wall-stun).
	b.trigger_recoil(Vector2(dir))
	_play_sfx("CLINK")
	_request_shake(GameConfig.SHAKE_WALL_SHATTER * 0.45)
	if effects_enabled:
		if effects_enabled and services != null:
			services.spawn_sparkle_puff(tile_to_world(target), GameConfig.COLOR_GOLD_SHARD)
	_emit_telemetry("diamond_bump", {"cell": [target.x, target.y]})
	return "anchored_bump"


func _launch_block_slide(b: Block, dir: Vector2i) -> void:
	var start_cell := b.cell
	blocks.erase(start_cell)
	pushed_blocks.erase(b)
	b.hatch_locked = false
	b.hatch_progress = 0.0
	sliding_blocks.append(b)
	b.start_slide(dir, config.get_slide_speed())
	b.position = pos_cells_to_local(b.pos)
	b.z_index = 8
	_bfs_dirty = true
	_play_sfx("PUSH")
	_request_shake(1.6)
	events.block_slid.emit(start_cell, dir)
	_emit_telemetry("block_slid", {"from": [start_cell.x, start_cell.y], "dir": [dir.x, dir.y]})
	_notify_readout_changed()


func _classify_slide_target(next_cell: Vector2i) -> int:
	## 0 = free for block center, 1 = wall/edge, 2 = stationary block, 4 = soft (player / spawning).
	if not is_in_bounds(next_cell) or is_wall(next_cell):
		return 1
	if has_block_at(next_cell):
		return 2
	# Soft obstacles prevent a block from settling on top of the player or a telegraphing critter.
	if player != null and not player.dying and not player.dead:
		if Vector2(player.pos).distance_to(Vector2(next_cell)) < 0.52:
			return 4
	for e in enemies:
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
			_sweep_crush_enemies(b, b.pos, stop_pos)
			if b.destroyed:
				return
			b.pos = stop_pos
			b.frac = 0.0
			_on_slide_impact(b, next_cell, obstacle)
			return

		var avail := 1.0 - b.frac
		var move_f := minf(budget, avail)
		var seg_end := Vector2(b.cell) + dv * (b.frac + move_f)
		var killed_now := _sweep_crush_enemies(b, b.pos, seg_end)
		b.pos = seg_end
		b.frac += move_f
		budget -= move_f
		b.position = pos_cells_to_local(b.pos)

		if killed_now > 0 and config.slide_stops_on_enemy:
			_settle_block_at(b, b.cell, true)
			return

		if b.frac >= 0.999999:
			b.cell = next_cell
			b.frac = 0.0
			b.pos = Vector2(b.cell)
			b.position = pos_cells_to_local(b.pos)


func _on_slide_impact(b: Block, next_cell: Vector2i, obstacle: int) -> void:
	if b.destroyed:
		return
	match obstacle:
		4:
			# Soft obstacle (player or hatching critter): stop cleanly without breaking anything.
			_settle_block_at(b, b.cell, true)
			b.trigger_recoil(Vector2(b.slide_dir if b.slide_dir != Vector2i.ZERO else Vector2i.RIGHT))
			_play_sfx("BUMP", {"volume_db": -5.0, "pitch": 1.1})
		1:
			# WALL / boundary impact.
			if config.shatter_on_wall_impact:
				_destroy_block_entity(b, "wall_impact")
			else:
				_settle_block_at(b, b.cell, true)
				b.trigger_recoil(Vector2(b.slide_dir if b.slide_dir != Vector2i.ZERO else Vector2i.RIGHT))
				_play_sfx("BUMP", {"volume_db": -3.0, "pitch": 0.85})
		2:
			if not has_block_at(next_cell):
				_settle_block_at(b, b.cell, true)
				return
			var other: Block = blocks[next_cell]
			var dir_v := Vector2(b.slide_dir)
			if other.kind == Block.Kind.DIAMOND:
				if config.diamond_behavior == LevelConfig.DiamondBehavior.HIGH_VALUE_SHATTER:
					match config.block_impact_mode:
						LevelConfig.BlockImpactMode.STOP:
							other.trigger_recoil(dir_v)
							_play_sfx("CLINK")
							_settle_block_at(b, b.cell, true)
						LevelConfig.BlockImpactMode.SHATTER_HIT_AND_STOP:
							_destroy_block_entity(other, "block_impact")
							_settle_block_at(b, b.cell, true)
						LevelConfig.BlockImpactMode.BOTH_SHATTER:
							_destroy_block_entity(other, "mutual_impact")
							_destroy_block_entity(b, "mutual_impact")
							return
				else:
					# Indestructible diamond blocks stop sliding blocks!
					other.trigger_recoil(dir_v)
					_play_sfx("CLINK")
					_settle_block_at(b, b.cell, true)
					if effects_enabled and services != null:
						_fx_call("spawn_sparkle_puff", tile_to_world(next_cell), GameConfig.COLOR_GOLD_SHARD)
			else:
				# Stationary BLOCK impact — deterministic BlockImpactMode table.
				match config.block_impact_mode:
					LevelConfig.BlockImpactMode.STOP:
						if config.crack_blocks_on_impact:
							var br := other.apply_crack_damage(GameConfig.SLIDE_IMPACT_GRAZE_DAMAGE)  ## Impact graze.
							if br:
								_destroy_block_entity(other, "block_impact_cracked")
							else:
								other.mark_visual_dirty()
								_play_sfx("CRACK")
						other.trigger_recoil(dir_v)
						_play_sfx("BUMP", {"pitch": 0.9})
						_settle_block_at(b, b.cell, true)
					LevelConfig.BlockImpactMode.SHATTER_HIT_AND_STOP:
						_destroy_block_entity(other, "block_impact")
						_settle_block_at(b, b.cell, true)
					LevelConfig.BlockImpactMode.BOTH_SHATTER:
						_destroy_block_entity(other, "mutual_impact")
						_destroy_block_entity(b, "mutual_impact")
						return


func _settle_block_at(b: Block, stop_cell: Vector2i, evaluate_diamond: bool) -> void:
	if b.destroyed:
		return
	b.crush_chain = 0
	b.state = Block.BlockState.STATIONARY
	b.cell = stop_cell
	b.pos = Vector2(stop_cell)
	b.frac = 0.0
	b.slide_dir = Vector2i.ZERO
	sliding_blocks.erase(b)
	if has_block_at(stop_cell):
		# Extremely defensive: if occupied unexpectedly, nudge to nearest free cell.
		var alt := _nearest_free_block_cell(stop_cell)
		if alt != Vector2i(-1, -1):
			stop_cell = alt
		b.cell = stop_cell
		b.pos = Vector2(stop_cell)
	blocks[stop_cell] = b
	b.z_index = 5
	b.position = pos_cells_to_local(b.pos)
	b.mark_visual_dirty()
	_bfs_dirty = true
	if b.kind == Block.Kind.DIAMOND and config.diamond_behavior == LevelConfig.DiamondBehavior.SLIDE_AND_ALIGN_BONUS and evaluate_diamond:
		_check_diamond_alignment(b)
	state.overlap_sweep_needed = true
	_notify_readout_changed()

## Occupancy-aware fallback cell search; returns Vector2i(-1, -1) when none is free.

func _nearest_free_block_cell(origin: Vector2i) -> Vector2i:
	return spawning.nearest_free_block_cell(origin)


func _destroy_block_entity(b: Block, cause: String) -> void:
	if b == null or b.destroyed:
		return
	var bcell := b.cell
	var kind := b.kind
	if blocks.has(bcell) and blocks[bcell] == b:
		blocks.erase(bcell)
	sliding_blocks.erase(b)
	pushed_blocks.erase(b)
	b.destroyed = true
	b.state = Block.BlockState.SHATTERED
	b.hatch_locked = false
	b.visible = false
	state.unregister_block(kind)
	state.unmark_visual_active(b)

	var world_p := tile_to_world(bcell)
	var is_player_shatter := cause in ["backed_crush", "diamond_bonus"]
	# hatch_burst and respawn_clear are deliberate instant safety clears (they free a
	# telegraph cell or player spawn); they bypass the normalized damage model on purpose.
	if cause not in ["enemy_dig", "hatch_burst", "respawn_clear"] and kind == Block.Kind.BLOCK:
		round_blocks_shattered += 1

	if kind == Block.Kind.BLOCK:
		if config.shatter_block_points > 0 and is_player_shatter:
			round_shatter_points += config.shatter_block_points
			_award_score(config.shatter_block_points, "shatter", world_p)
		if effects_enabled and services != null:
			_fx_call("spawn_block_shatter", world_p, true)
		_play_sfx("SHATTER")
		_request_shake(GameConfig.SHAKE_WALL_SHATTER)
	else:
		# Destructible HIGH_VALUE_SHATTER diamond.
		if config.diamond_behavior == LevelConfig.DiamondBehavior.HIGH_VALUE_SHATTER:
			var pts := config.diamond_shatter_points
			round_diamond_points += pts
			_add_score(pts)
			if effects_enabled and services != null:
				_fx_call("spawn_diamond_burst", world_p)
				_fx_call("spawn_score_text", world_p, "DIAMOND +%d" % pts, GameConfig.COLOR_GOLD_SHARD, 22)
			_play_sfx("DIAMOND")
			_request_shake(GameConfig.SHAKE_DIAMOND)
			events.diamond_bonus.emit(pts, world_p)
			events.score_event.emit(pts, "diamond", world_p)

	_retire_node(b)
	_bfs_dirty = true
	events.block_shattered.emit(bcell, cause)
	_emit_telemetry("block_shatter", {"cell": [bcell.x, bcell.y], "cause": cause})
	_notify_readout_changed()


func shatter_block_at(cell_pos: Vector2i, cause: String = "backed_crush", _award_points: bool = true) -> bool:
	if not has_block_at(cell_pos):
		return false
	var b: Block = blocks[cell_pos]
	if b.kind == Block.Kind.DIAMOND and config.diamond_behavior != LevelConfig.DiamondBehavior.HIGH_VALUE_SHATTER:
		return false
	_destroy_block_entity(b, cause)
	return true

# ---------------------------------------------------------------------------
# Diamond alignment bonus
# ---------------------------------------------------------------------------


func _is_diamond_cell(c: Vector2i) -> bool:
	return rules.is_diamond_cell(c)


func _check_diamond_alignment(anchor: Block) -> void:
	if _diamond_bonus_awarded:
		return  ## Align-3 bonus pays out only once per level.
	var c := anchor.cell
	var qualifying_runs: Array = []
	for axis_dir in [Vector2i.RIGHT, Vector2i.DOWN]:
		var start_c := c
		while _is_diamond_cell(start_c - axis_dir):
			start_c -= axis_dir
		var run_cells: Array[Vector2i] = []
		var p := start_c
		while _is_diamond_cell(p):
			run_cells.append(p)
			p += axis_dir
		if run_cells.size() >= maxi(2, config.diamond_align_count):
			qualifying_runs.append(run_cells)

	if qualifying_runs.is_empty():
		return
	_diamond_bonus_awarded = true

	var total_pts := 0
	for run_arr in qualifying_runs:
		var cells_in_run: Array = run_arr
		total_pts += config.diamond_align_points
		round_diamond_bonuses += 1
		for dc in cells_in_run:
			if effects_enabled and services != null:
				_fx_call("spawn_diamond_burst", tile_to_world(dc))

	round_diamond_points += total_pts
	_add_score(total_pts)
	if services != null:
		services.record_diamond_bonus()
		if services.game_manager != null and services.game_manager.has_signal("diamond_bonus_awarded"):
			services.game_manager.emit_signal("diamond_bonus_awarded", total_pts)

	# Classic Pengo diamond reward: stuns every active critter on the board.
	stun_enemies_around(c, 99, config.diamond_align_stun_duration, true)
	_play_sfx("DIAMOND")
	_request_shake(GameConfig.SHAKE_DIAMOND)
	if services != null:
		services.request_hit_stop(0.06)
	var center_world := tile_to_world(c)
	if effects_enabled and services != null:
		_fx_call("spawn_score_text", center_world, "DIAMOND BONUS! +%d" % total_pts, GameConfig.COLOR_GOLD_SHARD, 26)
	events.diamond_bonus.emit(total_pts, center_world)
	events.score_event.emit(total_pts, "diamond", center_world)
	_emit_telemetry("diamond_alignment", {"points": total_pts, "lines": qualifying_runs.size()})
	_notify_readout_changed()


func get_longest_diamond_run() -> int:
	return rules.get_longest_diamond_run()

# ---------------------------------------------------------------------------
# Stun & vibration helpers
# ---------------------------------------------------------------------------

