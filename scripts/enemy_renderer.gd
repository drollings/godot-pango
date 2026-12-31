class_name EnemyRenderer
extends RefCounted

## Bee rendering for Enemy: body by view (side/front/back), spawn telegraph,
## stun stars, and angry/face details. Invoked from Enemy._draw so draw
## commands stay on the enemy item; reads all state from the owning enemy.

var enemy = null  ## Owning Enemy (untyped to avoid a cyclic class reference).

var _shell: StyleBoxFlat = null  ## Cached spawning-shell style (colors mutated per draw).

func _get_shell() -> StyleBoxFlat:
	if _shell == null:
		_shell = StyleBoxFlat.new()
		_shell.set_border_width_all(2.2)
		_shell.set_corner_radius_all(7)
	return _shell

func draw_enemy() -> void:
	if enemy == null or enemy.dead or enemy.board == null:
		return
	var cell_px: float = float(enemy.board.cell_size)
	var r := cell_px * 0.35

	# Floor hatch telegraph ring (drawn on floor below shell, upright).
	if enemy.state == Enemy.State.SPAWNING:
		var prog := clampf(1.0 - enemy.get_state_time_left() / maxf(enemy.telegraph_total, 0.01), 0.0, 1.0)
		var pulse := 0.6 + 0.4 * sin(enemy.anim_clock * (10.0 + prog * 22.0))
		var ring_col := Color(1.0, 0.78 - 0.25 * (1.0 - prog), 0.28, 0.55 + 0.35 * pulse)
		enemy.draw_arc(Vector2.ZERO, r + 6.0, 0, TAU, 32, Color(0.12, 0.06, 0.01, 0.7), 4.5, true)
		enemy.draw_arc(Vector2.ZERO, r + 6.0, -PI * 0.5, -PI * 0.5 + TAU * maxf(0.04, prog), 36, ring_col, 3.2, true)

	var body_col: Color = enemy.body_color
	if enemy.state == Enemy.State.CHASE:
		body_col = enemy.body_color.lerp(GameConfig.ENEMY_CHASE_COLOR, 0.55)
	elif enemy.state == Enemy.State.STUNNED:
		body_col = enemy.body_color.lerp(GameConfig.ENEMY_STUN_COLOR, 0.75)
	if enemy.angry and enemy.state != Enemy.State.STUNNED:
		body_col = body_col.lerp(Color("ff7a3c"), 0.45)  ## Angry bees flush hot orange.

	# Upright floor shadow.
	GameConfig.draw_ellipse(enemy, Vector2(0, r * 1.02), Vector2(r * 0.88, r * 0.28), Color(0, 0, 0, 0.48))

	if enemy.state == Enemy.State.CHASE:
		enemy.draw_arc(Vector2.ZERO, r + 4.0, 0, TAU, 32, Color(1.0, 0.55, 0.12, 0.25 + 0.15 * sin(enemy.anim_clock * 12.0)), 2.2, true)

	var bob := -absf(sin(enemy.walk_phase)) * 2.0 if (enemy.moving and enemy.state != Enemy.State.STUNNED) else 0.0
	var wob_x := sin(enemy.anim_clock * 32.0) * 2.2 if enemy.state == Enemy.State.STUNNED else 0.0
	var origin := Vector2(wob_x, bob)
	var mode: int = enemy.get_view_mode()

	match mode:
		Enemy.View.SIDE:
			var flip := -1.0 if enemy.facing.x < 0 else 1.0
			enemy.draw_set_transform(origin, 0.0, Vector2(flip, 1.0))
			draw_side_bee(r, body_col)
		Enemy.View.FRONT:
			enemy.draw_set_transform(origin, 0.0, Vector2.ONE)
			draw_front_bee(r, body_col)
		Enemy.View.BACK:
			enemy.draw_set_transform(origin, 0.0, Vector2.ONE)
			draw_back_bee(r, body_col)

	enemy.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# STUNNED stars orbiting overhead + warm halo. The stars (and halo) fade
	# out across the final second of the stun (enemy.get_state_time_left() = remaining time).
	if enemy.state == Enemy.State.STUNNED:
		var star_alpha := clampf(enemy.get_state_time_left(), 0.0, 1.0)
		enemy.draw_arc(Vector2(0, -r * 0.1), r + 3.0, 0, TAU, 28, Color(1.0, 0.88, 0.4, 0.45 * star_alpha), 1.6, true)
		for i in range(3):
			var a: float = enemy.anim_clock * 6.0 + float(i) * TAU / 3.0
			var sp := Vector2(cos(a) * (r * 0.85), -r * 1.22 + sin(a) * 3.5)
			var star_col := GameConfig.COLOR_GOLD_SHARD
			star_col.a = star_alpha
			draw_star(sp, 4.5, star_col)

	# SPAWNING warm translucent shell + cracks (upright, unrotated).
	if enemy.state == Enemy.State.SPAWNING:
		var prog := clampf(1.0 - enemy.get_state_time_left() / maxf(enemy.telegraph_total, 0.01), 0.0, 1.0)
		var flash := 0.55 + 0.4 * sin(enemy.anim_clock * (14.0 + prog * 24.0))
		var shell := _get_shell()
		shell.bg_color = Color(1.0, 0.48, 0.36, 0.35 + 0.22 * flash)
		shell.border_color = Color(1.0, 0.94, 0.6, 0.92)
		enemy.draw_style_box(shell, Rect2(-r * 1.05, -r * 1.15, r * 2.1, r * 2.2))
		if prog > 0.3:
			enemy.draw_polyline(PackedVector2Array([Vector2(-r * 0.8, -r * 0.8), Vector2(-r * 0.1, -r * 0.15), Vector2(-r * 0.35, r * 0.55)]), Color(1, 0.97, 0.8, 0.92), 2.2, true)
		if prog > 0.6:
			enemy.draw_polyline(PackedVector2Array([Vector2(r * 0.7, -r * 0.9), Vector2(r * 0.1, r * 0.05), Vector2(r * 0.6, r * 0.7)]), Color(1, 0.97, 0.8, 0.92), 2.2, true)

	var gm := GameConfig.gm()
	if gm != null and bool(gm.get("debug_hud")):
		var labels := ["SPAWN", "PATROL", "CHASE", "STUN"]
		var txt: String = labels[clampi(enemy.state, 0, 3)]
		enemy.draw_string_outline(GameConfig.hud_font(), Vector2(0, -r - 18), txt, HORIZONTAL_ALIGNMENT_CENTER, -1.0, 11, 3, Color(0, 0, 0, 0.9))
		enemy.draw_string(GameConfig.hud_font(), Vector2(0, -r - 18), txt, HORIZONTAL_ALIGNMENT_CENTER, -1.0, 11, GameConfig.COLOR_HUD_TEXT)

func bee_ellipse(c: Vector2, radii: Vector2, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(24):
		var a := TAU * float(i) / 24.0
		pts.append(c + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	enemy.draw_colored_polygon(pts, col)
	var closed := pts.duplicate()
	closed.append(pts[0])
	enemy.draw_polyline(closed, GameConfig.COLOR_OUTLINE, 2.3, true)

func bee_foot(p: Vector2, rx: float) -> void:
	GameConfig.draw_ellipse(enemy, p, Vector2(rx, rx * 0.58), GameConfig.BEE_SHADE, GameConfig.COLOR_OUTLINE, 1.5, 0.0, 14)

func bee_eye_normal(p: Vector2, rad: float) -> void:
	enemy.draw_circle(p, rad, GameConfig.COLOR_OUTLINE)
	enemy.draw_circle(p, rad - 1.4, Color("fffbe6"))
	enemy.draw_circle(p + Vector2(rad * 0.12, rad * 0.06), rad * 0.52, Color("2c1706"))
	enemy.draw_circle(p + Vector2(-rad * 0.05, -rad * 0.25), rad * 0.18, Color.WHITE)

func bee_eye_x(p: Vector2, sz: float) -> void:
	enemy.draw_circle(p, sz * 1.15, GameConfig.COLOR_OUTLINE)
	enemy.draw_circle(p, sz, Color("fffbe6"))
	enemy.draw_line(p + Vector2(-sz * 0.55, -sz * 0.55), p + Vector2(sz * 0.55, sz * 0.55), GameConfig.COLOR_OUTLINE, 2.0, true)
	enemy.draw_line(p + Vector2(sz * 0.55, -sz * 0.55), p + Vector2(-sz * 0.55, sz * 0.55), GameConfig.COLOR_OUTLINE, 2.0, true)

func draw_side_bee(r: float, col: Color) -> void:
	# Drawn enemy.facing +X (mirrored for -X).
	var step_off := sin(enemy.walk_phase) * 3.6 if enemy.moving and enemy.state != Enemy.State.STUNNED else 0.0
	bee_foot(Vector2(-r * 0.25 - step_off, r * 0.98), r * 0.3)
	bee_foot(Vector2(r * 0.30 + step_off, r * 0.98), r * 0.3)

	# Back antenna behind head silhouette.
	enemy.draw_line(Vector2(-r * 0.15, -r * 0.78), Vector2(-r * 0.35, -r * 1.18), GameConfig.COLOR_OUTLINE, 2.6, true)
	enemy.draw_circle(Vector2(-r * 0.35, -r * 1.2), r * 0.14, GameConfig.BEE_SHADE)
	enemy.draw_arc(Vector2(-r * 0.35, -r * 1.2), r * 0.14, 0, TAU, 14, GameConfig.COLOR_OUTLINE, 1.6, true)

	# Cream-yellow body (upright oval).
	bee_ellipse(Vector2(0, 0), Vector2(r * 0.98, r * 0.98), col)
	# Rear golden shade crescent.
	GameConfig.draw_ellipse(enemy, Vector2(-r * 0.46, r * 0.2), Vector2(r * 0.36, r * 0.58), GameConfig.BEE_SHADE.lerp(col, 0.35))

	# Side wing on flank (flutters gently).
	var wing_y := sin(enemy.anim_clock * 24.0) * 2.0 if enemy.moving and enemy.state != Enemy.State.STUNNED else 0.0
	GameConfig.draw_ellipse(enemy, Vector2(-r * 0.28, -r * 0.05 + wing_y), Vector2(r * 0.42, r * 0.24), Color(1.0, 0.97, 0.78), GameConfig.COLOR_OUTLINE, 1.6, -0.25, 18)

	# Front antenna leaning forward.
	enemy.draw_line(Vector2(r * 0.22, -r * 0.82), Vector2(r * 0.5, -r * 1.24), GameConfig.COLOR_OUTLINE, 2.8, true)
	enemy.draw_circle(Vector2(r * 0.52, -r * 1.26), r * 0.16, GameConfig.BEE_COLOR)
	enemy.draw_arc(Vector2(r * 0.52, -r * 1.26), r * 0.16, 0, TAU, 14, GameConfig.COLOR_OUTLINE, 1.6, true)

	# Eye near front (+X).
	var ep := Vector2(r * 0.38, -r * 0.20)
	if enemy.state == Enemy.State.STUNNED:
		bee_eye_x(ep, r * 0.26)
	else:
		bee_eye_normal(ep, r * 0.31)
		if enemy.angry:
			# Angry brow slashing down toward the beak over the eye.
			enemy.draw_line(Vector2(r * 0.10, -r * 0.54), Vector2(r * 0.62, -r * 0.36), GameConfig.COLOR_OUTLINE, 3.2, true)
		if enemy.state == Enemy.State.CHASE:
			enemy.draw_line(Vector2(r * 0.16, -r * 0.46), Vector2(r * 0.58, -r * 0.28), GameConfig.COLOR_OUTLINE, 2.8, true)
			enemy.draw_circle(Vector2(r * 0.32, r * 0.16), r * 0.18, Color(1.0, 0.45, 0.2, 0.45))

	# Tiny mouth at front (frown when enemy.angry).
	if enemy.state == Enemy.State.STUNNED:
		enemy.draw_polyline(PackedVector2Array([Vector2(r * 0.76, r * 0.22), Vector2(r * 0.86, r * 0.16), Vector2(r * 0.94, r * 0.24)]), GameConfig.COLOR_OUTLINE, 1.8, true)
	elif enemy.angry:
		enemy.draw_polyline(PackedVector2Array([Vector2(r * 0.62, r * 0.32), Vector2(r * 0.78, r * 0.22), Vector2(r * 0.94, r * 0.32)]), GameConfig.COLOR_OUTLINE, 2.2, true)
	else:
		enemy.draw_arc(Vector2(r * 0.76, r * 0.08), r * 0.16, 0.2, PI * 0.75, 10, GameConfig.COLOR_OUTLINE, 1.8, true)

func draw_front_bee(r: float, col: Color) -> void:
	# Two antennae (unrotated, symmetric) drawn behind body.
	for sx in [-1.0, 1.0]:
		enemy.draw_line(Vector2(sx * r * 0.3, -r * 0.8), Vector2(sx * r * 0.52, -r * 1.24), GameConfig.COLOR_OUTLINE, 2.6, true)
		enemy.draw_circle(Vector2(sx * r * 0.54, -r * 1.26), r * 0.16, GameConfig.BEE_COLOR)
		enemy.draw_arc(Vector2(sx * r * 0.54, -r * 1.26), r * 0.16, 0, TAU, 14, GameConfig.COLOR_OUTLINE, 1.6, true)

	var step_a := cos(enemy.walk_phase) * 1.8 if enemy.moving and enemy.state != Enemy.State.STUNNED else 0.0
	bee_foot(Vector2(-r * 0.36, r * 0.98 - step_a), r * 0.3)
	bee_foot(Vector2(r * 0.36, r * 0.98 + step_a), r * 0.3)

	# Side nubs / wings left & right.
	GameConfig.draw_ellipse(enemy, Vector2(-r * 0.96, r * 0.06), Vector2(r * 0.22, r * 0.38), Color(1.0, 0.96, 0.75), GameConfig.COLOR_OUTLINE, 1.6, -0.2, 16)
	GameConfig.draw_ellipse(enemy, Vector2(r * 0.96, r * 0.06), Vector2(r * 0.22, r * 0.38), Color(1.0, 0.96, 0.75), GameConfig.COLOR_OUTLINE, 1.6, 0.2, 16)

	# Body.
	bee_ellipse(Vector2(0, 0), Vector2(r * 1.0, r * 1.0), col)
	enemy.draw_arc(Vector2(0, -r * 0.05), r * 0.72, -2.5, -1.7, 10, Color(1.0, 0.99, 0.86, 0.8), 2.4, true)

	# Two eyes enemy.facing camera.
	for sx in [-1.0, 1.0]:
		var ep := Vector2(sx * r * 0.33, -r * 0.16)
		if enemy.state == Enemy.State.STUNNED:
			bee_eye_x(ep, r * 0.24)
		else:
			bee_eye_normal(ep, r * 0.28)
			if enemy.angry:
				# Angry brow: rises toward the outer edge, inner end lowered toward the beak.
				enemy.draw_line(Vector2(sx * r * 0.54, -r * 0.52), Vector2(sx * r * 0.14, -r * 0.36), GameConfig.COLOR_OUTLINE, 3.2, true)

		if enemy.state == Enemy.State.CHASE:
			enemy.draw_line(Vector2(sx * r * 0.14, -r * 0.42), Vector2(sx * r * 0.52, -r * 0.26), GameConfig.COLOR_OUTLINE, 2.6, true)
			enemy.draw_circle(Vector2(sx * r * 0.56, r * 0.12), r * 0.15, Color(1.0, 0.45, 0.2, 0.42))

	# Mouth / little proboscis beak (frown when enemy.angry).
	if enemy.state == Enemy.State.STUNNED:
		enemy.draw_polyline(PackedVector2Array([Vector2(-r * 0.18, r * 0.26), Vector2(0, r * 0.18), Vector2(r * 0.18, r * 0.26)]), GameConfig.COLOR_OUTLINE, 2.0, true)
	elif enemy.angry:
		enemy.draw_polyline(PackedVector2Array([Vector2(-r * 0.20, r * 0.32), Vector2(0, r * 0.22), Vector2(r * 0.20, r * 0.32)]), GameConfig.COLOR_OUTLINE, 2.4, true)
	else:
		var mouth := PackedVector2Array([Vector2(-r * 0.20, r * 0.20), Vector2(r * 0.20, r * 0.20), Vector2(0, r * 0.36)])
		enemy.draw_colored_polygon(mouth, GameConfig.BEE_SHADE)
		enemy.draw_polyline(PackedVector2Array([mouth[0], mouth[2], mouth[1]]), GameConfig.COLOR_OUTLINE, 1.8, true)

func draw_back_bee(r: float, col: Color) -> void:
	# Moving UP away from camera -> back of head/body: antenna tips peeking behind, NO face.
	for sx in [-1.0, 1.0]:
		enemy.draw_line(Vector2(sx * r * 0.26, -r * 0.82), Vector2(sx * r * 0.34, -r * 1.12), GameConfig.COLOR_OUTLINE, 2.4, true)
		enemy.draw_circle(Vector2(sx * r * 0.35, -r * 1.14), r * 0.14, GameConfig.BEE_COLOR)
		enemy.draw_arc(Vector2(sx * r * 0.35, -r * 1.14), r * 0.14, 0, TAU, 12, GameConfig.COLOR_OUTLINE, 1.5, true)

	var step_a := cos(enemy.walk_phase) * 1.8 if enemy.moving and enemy.state != Enemy.State.STUNNED else 0.0
	bee_foot(Vector2(-r * 0.34, r * 0.98 - step_a), r * 0.3)
	bee_foot(Vector2(r * 0.34, r * 0.98 + step_a), r * 0.3)

	# Side wings peeking at flanks.
	GameConfig.draw_ellipse(enemy, Vector2(-r * 0.95, r * 0.12), Vector2(r * 0.2, r * 0.34), GameConfig.BEE_SHADE, GameConfig.COLOR_OUTLINE, 1.5, 0.25, 16)
	GameConfig.draw_ellipse(enemy, Vector2(r * 0.95, r * 0.12), Vector2(r * 0.2, r * 0.34), GameConfig.BEE_SHADE, GameConfig.COLOR_OUTLINE, 1.5, -0.25, 16)

	# Back body.
	bee_ellipse(Vector2(0, 0), Vector2(r * 1.0, r * 1.0), col)

	# Bee honey stripes across back: bold horizontal amber bands (clearly NOT a face).
	var band_col := Color("c65a2e") if enemy.angry else GameConfig.BEE_SHADE  ## Angry backs flush burnt orange.
	for band_y in [-r * 0.34, r * 0.02, r * 0.38]:
		enemy.draw_line(Vector2(-r * 0.78, band_y), Vector2(r * 0.78, band_y), GameConfig.COLOR_OUTLINE, 7.0, true)
		enemy.draw_line(Vector2(-r * 0.76, band_y), Vector2(r * 0.76, band_y), band_col, 4.4, true)
	# Top-back soft highlight band.
	enemy.draw_line(Vector2(-r * 0.52, -r * 0.64), Vector2(r * 0.52, -r * 0.64), Color(1.0, 0.99, 0.88, 0.8), 3.0, true)

func draw_star(center: Vector2, sz: float, col: Color) -> void:
	var pts := PackedVector2Array([
		center + Vector2(0, -sz),
		center + Vector2(sz * 0.28, -sz * 0.28),
		center + Vector2(sz, 0),
		center + Vector2(sz * 0.28, sz * 0.28),
		center + Vector2(0, sz),
		center + Vector2(-sz * 0.28, sz * 0.28),
		center + Vector2(-sz, 0),
		center + Vector2(-sz * 0.28, -sz * 0.28),
	])
	enemy.draw_colored_polygon(pts, col)
