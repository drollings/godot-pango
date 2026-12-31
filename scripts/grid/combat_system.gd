class_name CombatSystem
extends GameSystemBase

## Extracted from GridBoard; operates on typed MatchState and collaborators.
## Host is used only for public Node2D transform/redraw needs.

func _sweep_crush_enemies(b: Block, seg_a: Vector2, seg_b: Vector2) -> int:
	var killed := 0
	# Reverse-order in-place: _eliminate_enemy erases from `enemies` immediately,
	# which cannot disturb indices not yet visited.
	for ei in range(enemies.size() - 1, -1, -1):
		if ei >= enemies.size():
			continue
		var e: Enemy = enemies[ei]
		if not is_instance_valid(e) or e.dead or not e.can_be_crushed():
			continue
		if _point_segment_distance(e.pos, seg_a, seg_b) <= GameConfig.SLIDE_HIT_RADIUS:
			b.crush_chain += 1
			var chain := b.crush_chain
			if e.crush():
				_eliminate_enemy(e, chain, b)
				killed += 1
	return killed


func _point_segment_distance(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 0.000001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)

## Angers the hive (angry faces, chew-ready). Anger is SHARED hive-wide: every
## live bee shares the same state (new spawns sync from bees_angry), and each
## angering event stacks +1 madness. It persists until
## enemies are reset on respawn / a new level loads — destroying blocks does
## NOT calm the bees. `e` may be null (wall kick with no live bee yet).

func anger_enemy(e: Enemy, cause: String) -> void:
	var newly := not bees_angry
	bees_angry = true
	bee_madness = mini(GameConfig.BEE_MAX_MADNESS, bee_madness + 1)
	for other in enemies:
		if is_instance_valid(other) and not other.dead:
			other.angry = true
			other.chew_cooldown = 0.0
			other.no_path_timer = 0.0
	if not newly:
		return
	if e != null and is_instance_valid(e) and effects_enabled and services != null:
		_fx_call("spawn_sparkle_puff", pos_cells_to_world(e.pos), Color("ff7a3c"))
	var cell_dbg := [e.cell.x, e.cell.y] if e != null and is_instance_valid(e) else [-1, -1]
	_emit_telemetry("bee_angered", {"cause": cause, "cell": cell_dbg, "madness": bee_madness})

## Anger eligibility: alive, hatched, not stunned, not already angry.

func _is_anger_eligible(e: Enemy) -> bool:
	return is_instance_valid(e) and not e.dead and not e.angry and e.state != Enemy.State.SPAWNING and e.state != Enemy.State.STUNNED

## Picks a random remaining eligible bee and angers it. Deterministic via board.rng.

func _anger_random_bee(cause: String) -> bool:
	var candidates: Array[Enemy] = []
	for e in enemies:
		if _is_anger_eligible(e):
			candidates.append(e)
	if candidates.is_empty():
		return false
	var chosen: Enemy = candidates[rng.randi_range(0, candidates.size() - 1)]
	anger_enemy(chosen, cause)
	return true


func _eliminate_enemy(e: Enemy, chain: int, _b: Block) -> void:
	enemies.erase(e)
	state.unregister_stunned(e)
	var world_p := pos_cells_to_world(e.pos)
	var pts := config.get_combo_points(chain)
	round_crush_points += pts
	round_enemies_crushed += 1
	eliminated_count += 1
	round_best_chain = maxi(round_best_chain, chain)

	if services != null:
		services.record_enemy_crushed(chain)
		_add_score(pts)

	var label := "+%d" % pts
	if chain >= 2:
		label = "x%d CRUSH! +%d" % [chain, pts]
	var text_col := GameConfig.COLOR_HUD_GOLD if chain >= 2 else GameConfig.COLOR_HUD_CREAM
	if effects_enabled and services != null:
		_fx_call("spawn_crush_burst", world_p, e.body_color, chain)
		_fx_call("spawn_score_text", world_p, label, text_col, 23 if chain >= 2 else 20)

	_play_sfx("SQUISH", {"pitch": clampf(1.0 + float(chain - 1) * 0.13, 1.0, 1.85)})
	_request_shake(GameConfig.SHAKE_ENEMY_CRUSH + float(chain - 1) * GameConfig.SHAKE_COMBO_STEP)
	if chain >= 2 and services != null:
		var stop := minf(GameConfig.HIT_STOP_MAX, float(chain - 1) * GameConfig.HIT_STOP_PER_EXTRA_KILL)
		services.request_hit_stop(stop)

	# Crushes pull reinforcements in promptly (capped by hatch_after_crush_delay).
	_spawn_timer = minf(_spawn_timer, config.hatch_after_crush_delay)

	# Squishing a bee may anger a remaining bee (20% chance, seeded).
	if rng.randf() < GameConfig.SQUISH_ANGER_CHANCE:
		_anger_random_bee("squish")
	_retire_node(e)
	events.combo_achieved.emit(chain, pts, world_p)
	events.score_event.emit(pts, "crush", world_p)
	_emit_telemetry("enemy_crushed", {"chain": chain, "points": pts, "remaining": enemies_remaining()})
	_notify_readout_changed()


func _is_stun_enabled() -> bool:
	if config == null or not config.stun_enabled:
		return false
	if services != null and not services.is_stun_enabled_global():
		return false
	return true

## The player kicked/pecked the WALL facing it (either directly, or a block backed
## against it). ONLY the kicked section (top/bottom/left/right) of the wall
## visibly shakes, in a wave rippling outward from `impact_cell` along that side,
## and every bee NEXT TO THAT SECTION is stunned — period: no distance limit
## along the section, no stun-immunity grace. Bees next to other sections (or no
## wall) are unaffected; telegraphing (SPAWNING) bees cannot be stunned.
## Returns count.
## True if the bee touches a WALL belonging to the given section (TOP/BOTTOM/
## LEFT/RIGHT border side). For interior impacts (side == -1), the touched wall
## must be in the same contiguous run as the shake origin.

func is_bee_against_wall_section(e: Enemy, side: int) -> bool:
	if e == null or e.dead:
		return false
	var cells_to_check: Array[Vector2i] = [e.cell, Vector2i(roundi(e.pos.x), roundi(e.pos.y))]
	for c in cells_to_check:
		for d in GameConfig.DIRS:
			var nc := c + d
			if not is_wall(nc):
				continue
			if side >= 0:
				if _cell_on_wall_side(nc, side):
					return true
			elif _is_in_same_wall_run(nc):
				return true
	return false


func trigger_wall_vibration(impact_cell: Vector2i) -> int:
	_wall_shake_origin = impact_cell
	_wall_shake_side = _wall_side_of(impact_cell)
	_wall_shake_elapsed = 0.0
	_wall_shake_time_left = GameConfig.WALL_SHAKE_DURATION
	host.mark_visual_dirty()
	var count := 0
	if _is_stun_enabled():
		count = stun_enemies_around(impact_cell, 99, config.stun_duration, true, false, _wall_shake_side)
		_request_shake(GameConfig.SHAKE_WALL_SHATTER * 0.5)
	# RISK: kicking the wall has a 10% chance to add a bee to the quota.
	if rng.randf() < GameConfig.WALL_KICK_QUOTA_RISK_CHANCE:
		var bonus_bees := mini(GameConfig.WALL_KICK_BONUS_BEES, GameConfig.MAX_QUOTA_BEES - quota_total)
		if bonus_bees > 0:
			quota_total += bonus_bees  # quota never exceeds 16
			pending_spawn_budget += bonus_bees
			if effects_enabled and services != null:
				_fx_call("spawn_score_text", tile_to_world(impact_cell) + Vector2(0, -cell_size * 1.6), "MORE BEES! +%d" % bonus_bees, GameConfig.COLOR_HUD_RED, 19)
			_emit_telemetry("wall_kick_quota_risk", {"cell": [impact_cell.x, impact_cell.y], "quota": quota_total})
	# Kicking the wall also makes the bees mad (shared hive anger, stacks madness).
	var any_bee: Enemy = null
	for e in enemies:
		if is_instance_valid(e) and not e.dead:
			any_bee = e
			break
	anger_enemy(any_bee, "wall_kick")
	_emit_telemetry("wall_vibration", {"cell": [impact_cell.x, impact_cell.y], "stunned": count})
	_notify_readout_changed()
	return count

## Which border side a wall cell belongs to (TOP/BOTTOM/LEFT/RIGHT), or -1 for
## interior (non-border) wall cells. Corner cells check Y before X, so the two
## outer corners classify as TOP/BOTTOM by design.

func is_bee_against_wall(e: Enemy) -> bool:
	if e == null or e.dead:
		return false
	var cells_to_check: Array[Vector2i] = [e.cell, Vector2i(roundi(e.pos.x), roundi(e.pos.y))]
	for c in cells_to_check:
		for d in GameConfig.DIRS:
			if is_wall(c + d):
				return true
	return false


func stun_enemies_around(center_cell: Vector2i, radius_cells: int, duration: float, ignore_immunity: bool, require_against_wall: bool = false, wall_section: int = 99) -> int:
	var count := 0
	for e in enemies:
		if not is_instance_valid(e) or e.dead:
			continue
		if wall_section == 99:
			if require_against_wall and not is_bee_against_wall(e):
				continue
		elif not is_bee_against_wall_section(e, wall_section):
			continue  # Section-scoped wall stun: only bees next to the kicked section.
		var dx_c := absi(e.cell.x - center_cell.x) + absi(e.cell.y - center_cell.y)
		var dx_p := int(ceil(absf(e.pos.x - float(center_cell.x)) + absf(e.pos.y - float(center_cell.y))))
		if mini(dx_c, dx_p) <= radius_cells:
			if e.apply_stun(duration, ignore_immunity):
				count += 1
				if effects_enabled and services != null:
					_fx_call("spawn_sparkle_puff", pos_cells_to_world(e.pos), GameConfig.COLOR_GOLD_SHARD)
	if count > 0:
		_play_sfx("STUN")
		if effects_enabled and services != null:
			_fx_call("spawn_score_text", tile_to_world(center_cell) + Vector2(0, -cell_size * 1.05), "STUN!" if count == 1 else "STUN x%d!" % count, GameConfig.COLOR_HUD_ACCENT, 19)
		events.enemy_stunned_event.emit(count, center_cell)
	return count

# ---------------------------------------------------------------------------
# Reinforcements & hatching
# ---------------------------------------------------------------------------


func _resolve_slow_push_bees() -> void:
	if config == null:
		_just_finished_pushes.clear()
		return
	if pushed_blocks.is_empty() and _just_finished_pushes.is_empty():
		return
	state.resolution_scan_count += 1
	for b in pushed_blocks:
		if b == null or not is_instance_valid(b) or b.destroyed:
			continue
		_resolve_block_bees(b, b.push_dir)
	# Blocks whose push FINISHED this tick left pushed_blocks during the player
	# step, before this resolution ran — resolve them too, or a bee entering
	# their destination cell perpendicularly this very tick slips through.
	for entry in _just_finished_pushes:
		var fb: Block = entry["block"] as Block
		if fb != null and is_instance_valid(fb) and not fb.destroyed:
			_resolve_block_bees(fb, entry["dir"] as Vector2i)
	_just_finished_pushes.clear()
	_resolve_overlapping_bees()


func _resolve_block_bees(b: Block, push_dir: Vector2i) -> void:
	state.full_enemy_scan_count += 1
	var bpos := Vector2(b.pos)
	var pdir := Vector2(push_dir)
	var i := 0
	while i < enemies.size():
		var e: Enemy = enemies[i]
		if not is_instance_valid(e) or e.dead:
			i += 1
			continue
		if e.knockback_timer > 0.0:
			i += 1
			continue  # Already mid-shove from this contact (escapes ahead of the block).
		if Vector2(e.pos).distance_to(bpos) > 0.90:
			i += 1
			continue
		# Only shove bees in front of the block (not trailing behind it).
		if (Vector2(e.pos) - bpos).dot(pdir) < -0.05:
			i += 1
			continue
		_displace_or_crush_bee(e, b, push_dir)
		if i < enemies.size() and enemies[i] == e:
			i += 1

## Sweep for bees that ended up INSIDE a stationary block (e.g. entered the cell
## perpendicularly mid-step before the block settled there, or finished a step
## onto it). Enemy movement never re-validates a mid-step destination, so
## without this the bee would fly through the block and sting the player.
## Applies the same push-bee rules: shove out (backwards vs facing, else away),
## or squish when there is nowhere empty to go.

func _resolve_overlapping_bees() -> void:
	state.full_enemy_scan_count += 1
	var i := 0
	while i < enemies.size():
		var e: Enemy = enemies[i]
		if not is_instance_valid(e) or e.dead or e.knockback_timer > 0.0 or e.state == Enemy.State.SPAWNING:
			i += 1
			continue
		var anchor := Vector2i(roundi(e.pos.x), roundi(e.pos.y))
		if not blocks.has(anchor):
			i += 1
			continue
		var b: Block = blocks[anchor]
		if b == null or not is_instance_valid(b) or b.destroyed:
			i += 1
			continue
		_displace_or_crush_bee(e, b, Vector2i.ZERO)
		if i < enemies.size() and enemies[i] == e:
			i += 1

## Shared push-bee rule for one bee against one block: shove the bee away —
## first BACKWARDS relative to its facing, else away from the block along
## `fallback_dir` — if that cell is empty; otherwise squish it (when crushable).

func _displace_or_crush_bee(e: Enemy, b: Block, fallback_dir: Vector2i) -> void:
	# Anchor to the bee's nearest cell so mid-step bees are shoved from the cell they occupy.
	var anchor: Vector2i = Vector2i(roundi(e.pos.x), roundi(e.pos.y))
	var back_dir: Vector2i = -e.facing
	if back_dir == Vector2i.ZERO:
		back_dir = -fallback_dir if fallback_dir != Vector2i.ZERO else -e.last_move_dir
	var candidates: Array[Vector2i] = []
	if back_dir != Vector2i.ZERO:
		candidates.append(back_dir)
	if fallback_dir != Vector2i.ZERO and not candidates.has(fallback_dir):
		candidates.append(fallback_dir)  # Fallback: directly away from the block.
	var shoved := false
	for cand_dir in candidates:
		var bee_dest: Vector2i = anchor + cand_dir
		if _is_empty_space_for_bee(bee_dest, b, e):
			var from_c: Vector2i = e.cell
			e.apply_knockback_to(bee_dest, 0.14)
			_play_sfx("BUMP", {"volume_db": -5.0, "pitch": 1.15})
			_emit_telemetry("push_bee_shoved", {"from": [from_c.x, from_c.y], "to": [bee_dest.x, bee_dest.y]})
			shoved = true
			break
	if not shoved and e.can_be_crushed():
		# No empty space anywhere for the bee to go -> squished.
		if e.crush():
			_eliminate_enemy(e, 1, null)
			_emit_telemetry("push_bee_squished", {"points": config.get_combo_points(1)})


func _is_empty_space_for_bee(c: Vector2i, pushing_block: Block, ignore_bee: Enemy = null) -> bool:
	if not is_in_bounds(c) or is_wall(c) or has_block_at(c):
		return false
	if is_sliding_at(c) or is_pushed_block_near(c):
		return false
	if pushing_block != null and Vector2(pushing_block.pos).distance_to(Vector2(c)) < 0.85:
		return false
	if player != null and (player.get_reference_cell() == c or Vector2(player.pos).distance_to(Vector2(c)) < 0.7):
		return false
	# Another bee already occupying the destination counts as no empty space.
	for other in enemies:
		if other == ignore_bee or other == null or not is_instance_valid(other) or other.dead:
			continue
		if Vector2(other.pos).distance_to(Vector2(c)) < 0.6:
			return false
	return true


func _check_stunned_squish() -> void:
	if player == null or player.dying or player.dead:
		return
	if state.stunned_enemies.is_empty():
		return
	state.full_enemy_scan_count += 1
	var i := 0
	while i < enemies.size():
		var e: Enemy = enemies[i]
		if not is_instance_valid(e) or e.dead or e.state != Enemy.State.STUNNED:
			i += 1
			continue
		if _point_segment_distance(e.pos, _player_prev_pos, player.pos) <= GameConfig.STUNNED_SQUISH_RADIUS:
			if e.crush():
				# Same scoring, VFX, SFX and combo signal path as a block squish (chain = 1).
				_eliminate_enemy(e, 1, null)
				_emit_telemetry("stunned_squish", {"points": config.get_combo_points(1), "remaining": enemies_remaining()})
		if i < enemies.size() and enemies[i] == e:
			i += 1


func _handle_player_hit() -> void:
	if player_dying or round_over or game_over_active or victory_pending:
		return
	player_dying = true
	anger_roll_clock = 0.0  # Only the anger-roll clock resets on death; par time keeps running.
	_anger_last_second = 0
	_death_timer = GameConfig.RESPAWN_DELAY
	_death_game_over_fired = false
	if player != null:
		player.start_death_anim()

	var lives_left := _local_lives - 1
	if services != null:
		lives_left = services.lose_life()
	_local_lives = maxi(0, lives_left)

	if effects_enabled and services != null:
		var ppos = pos_cells_to_world(player.pos) if player != null else tile_to_world(player_spawn)
		_fx_call("spawn_crush_burst", ppos, GameConfig.COLOR_PANGO_GREEN, 2)
	_play_sfx("PLAYER_HIT")
	_request_shake(GameConfig.SHAKE_PLAYER_HIT)
	if services != null:
		services.request_hit_stop(0.09)
	events.player_hit_started.emit(_local_lives)
	_emit_telemetry("player_hit", {"lives": _local_lives})

