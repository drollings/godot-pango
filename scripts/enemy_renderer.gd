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
		enemy.draw_arc(Vector2.ZERO, r + 6.0, 0, TAU, 32, GamePalette.COLOR_ENEMY_RING_DARK, 4.5, true)
		enemy.draw_arc(Vector2.ZERO, r + 6.0, -PI * 0.5, -PI * 0.5 + TAU * maxf(0.04, prog), 36, ring_col, 3.2, true)

	var body_col: Color = enemy.body_color
	if enemy.state == Enemy.State.CHASE:
		body_col = enemy.body_color.lerp(GamePalette.ENEMY_CHASE_COLOR, 0.55)
	elif enemy.state == Enemy.State.STUNNED:
		body_col = enemy.body_color.lerp(GamePalette.ENEMY_STUN_COLOR, 0.75)
	if enemy.angry and enemy.state != Enemy.State.STUNNED:
		body_col = body_col.lerp(GamePalette.COLOR_ENEMY_ANGRY_FLUSH, 0.45)  ## Angry bees flush hot orange.

	# Upright floor shadow.
	GameDrawing.draw_ellipse(enemy, Vector2(0, r * 1.02), Vector2(r * 0.88, r * 0.28), GamePalette.COLOR_ENEMY_SHADOW)

	if enemy.state == Enemy.State.CHASE:
		var chase_halo := GamePalette.COLOR_ENEMY_CHASE_HALO
		chase_halo.a = 0.25 + 0.15 * sin(enemy.anim_clock * 12.0)
		enemy.draw_arc(Vector2.ZERO, r + 4.0, 0, TAU, 32, chase_halo, 2.2, true)

	var bob := -absf(sin(enemy.walk_phase)) * 2.0 if (enemy.moving and enemy.state != Enemy.State.STUNNED) else 0.0
	var wob_x := sin(enemy.anim_clock * 32.0) * 2.2 if enemy.state == Enemy.State.STUNNED else 0.0
	var origin := Vector2(wob_x, bob)
	var mode: int = enemy.get_view_mode()

	match mode:
		ObliqueView.View.SIDE:
			var flip := -1.0 if enemy.facing.x < 0 else 1.0
			enemy.draw_set_transform(origin, 0.0, Vector2(flip, 1.0))
			draw_side_bee(r, body_col)
		ObliqueView.View.FRONT:
			enemy.draw_set_transform(origin, 0.0, Vector2.ONE)
			draw_front_bee(r, body_col)
		ObliqueView.View.BACK:
			enemy.draw_set_transform(origin, 0.0, Vector2.ONE)
			draw_back_bee(r, body_col)

	enemy.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# STUNNED stars orbiting overhead + warm halo. The stars (and halo) fade
	# out across the final second of the stun (enemy.get_state_time_left() = remaining time).
	if enemy.state == Enemy.State.STUNNED:
		var star_alpha := clampf(enemy.get_state_time_left(), 0.0, 1.0)
		var halo_col := GamePalette.COLOR_ENEMY_STUN_HALO
		halo_col.a = 0.45 * star_alpha
		enemy.draw_arc(Vector2(0, -r * 0.1), r + 3.0, 0, TAU, 28, halo_col, 1.6, true)
		for i in range(3):
			var a: float = enemy.anim_clock * 6.0 + float(i) * TAU / 3.0
			var sp := Vector2(cos(a) * (r * 0.85), -r * 1.22 + sin(a) * 3.5)
			var star_col := GamePalette.COLOR_GOLD_SHARD
			star_col.a = star_alpha
			enemy.draw_colored_polygon(GameDrawing.star_points(sp, 4.5, 4.5 * 0.28 * sqrt(2.0), 4, -PI * 0.5), star_col)

	# SPAWNING warm translucent shell + cracks (upright, unrotated).
	if enemy.state == Enemy.State.SPAWNING:
		var prog := clampf(1.0 - enemy.get_state_time_left() / maxf(enemy.telegraph_total, 0.01), 0.0, 1.0)
		var flash := 0.55 + 0.4 * sin(enemy.anim_clock * (14.0 + prog * 24.0))
		var shell := _get_shell()
		var shell_bg := GamePalette.COLOR_ENEMY_SHELL_BG
		shell_bg.a = 0.35 + 0.22 * flash
		shell.bg_color = shell_bg
		shell.border_color = GamePalette.COLOR_ENEMY_SHELL_BORDER
		enemy.draw_style_box(shell, Rect2(-r * 1.05, -r * 1.15, r * 2.1, r * 2.2))
		if prog > 0.3:
			enemy.draw_polyline(PackedVector2Array([Vector2(-r * 0.8, -r * 0.8), Vector2(-r * 0.1, -r * 0.15), Vector2(-r * 0.35, r * 0.55)]), GamePalette.COLOR_ENEMY_SHELL_CRACK, 2.2, true)
		if prog > 0.6:
			enemy.draw_polyline(PackedVector2Array([Vector2(r * 0.7, -r * 0.9), Vector2(r * 0.1, r * 0.05), Vector2(r * 0.6, r * 0.7)]), GamePalette.COLOR_ENEMY_SHELL_CRACK, 2.2, true)

	var svc: GameServices = enemy.services if enemy.services != null else GameServices.from_tree()
	if svc.is_debug_hud():
		var labels := ["SPAWN", "PATROL", "CHASE", "STUN"]
		var txt: String = labels[clampi(enemy.state, 0, 3)]
		enemy.draw_string_outline(GameDrawing.hud_font(), Vector2(0, -r - 18), txt, HORIZONTAL_ALIGNMENT_CENTER, -1.0, 11, 3, GamePalette.COLOR_DEBUG_OUTLINE)
		enemy.draw_string(GameDrawing.hud_font(), Vector2(0, -r - 18), txt, HORIZONTAL_ALIGNMENT_CENTER, -1.0, 11, GamePalette.COLOR_HUD_TEXT)

func bee_foot(p: Vector2, rx: float) -> void:
	GameDrawing.draw_ellipse(enemy, p, Vector2(rx, rx * 0.58), GamePalette.BEE_SHADE, GamePalette.COLOR_OUTLINE, 1.5, 0.0, 14)

func bee_eye_normal(p: Vector2, rad: float) -> void:
	enemy.draw_circle(p, rad, GamePalette.COLOR_OUTLINE)
	enemy.draw_circle(p, rad - 1.4, GamePalette.COLOR_ENEMY_EYE_CREAM)
	enemy.draw_circle(p + Vector2(rad * 0.12, rad * 0.06), rad * 0.52, GamePalette.COLOR_ENEMY_PUPIL)
	enemy.draw_circle(p + Vector2(-rad * 0.05, -rad * 0.25), rad * 0.18, Color.WHITE)

func bee_eye_x(p: Vector2, sz: float) -> void:
	enemy.draw_circle(p, sz * 1.15, GamePalette.COLOR_OUTLINE)
	enemy.draw_circle(p, sz, GamePalette.COLOR_ENEMY_EYE_CREAM)
	enemy.draw_line(p + Vector2(-sz * 0.55, -sz * 0.55), p + Vector2(sz * 0.55, sz * 0.55), GamePalette.COLOR_OUTLINE, 2.0, true)
	enemy.draw_line(p + Vector2(sz * 0.55, -sz * 0.55), p + Vector2(-sz * 0.55, sz * 0.55), GamePalette.COLOR_OUTLINE, 2.0, true)

func draw_side_bee(r: float, col: Color) -> void:
	# Drawn enemy.facing +X (mirrored for -X).
	var step_off := sin(enemy.walk_phase) * 3.6 if enemy.moving and enemy.state != Enemy.State.STUNNED else 0.0
	bee_foot(Vector2(-r * 0.25 - step_off, r * 0.98), r * 0.3)
	bee_foot(Vector2(r * 0.30 + step_off, r * 0.98), r * 0.3)

	# Back antenna behind head silhouette.
	enemy.draw_line(Vector2(-r * 0.15, -r * 0.78), Vector2(-r * 0.35, -r * 1.18), GamePalette.COLOR_OUTLINE, 2.6, true)
	enemy.draw_circle(Vector2(-r * 0.35, -r * 1.2), r * 0.14, GamePalette.BEE_SHADE)
	enemy.draw_arc(Vector2(-r * 0.35, -r * 1.2), r * 0.14, 0, TAU, 14, GamePalette.COLOR_OUTLINE, 1.6, true)

	# Cream-yellow body (upright oval).
	GameDrawing.outlined_polygon(enemy, GameDrawing.ellipse_points(Vector2(0, 0), Vector2(r * 0.98, r * 0.98), 0.0, 24), col, GamePalette.COLOR_OUTLINE, 2.3)
	# Rear golden shade crescent.
	GameDrawing.draw_ellipse(enemy, Vector2(-r * 0.46, r * 0.2), Vector2(r * 0.36, r * 0.58), GamePalette.BEE_SHADE.lerp(col, 0.35))

	# Side wing on flank (flutters gently).
	var wing_y := sin(enemy.anim_clock * 24.0) * 2.0 if enemy.moving and enemy.state != Enemy.State.STUNNED else 0.0
	GameDrawing.draw_ellipse(enemy, Vector2(-r * 0.28, -r * 0.05 + wing_y), Vector2(r * 0.42, r * 0.24), GamePalette.COLOR_ENEMY_WING, GamePalette.COLOR_OUTLINE, 1.6, -0.25, 18)

	# Front antenna leaning forward.
	enemy.draw_line(Vector2(r * 0.22, -r * 0.82), Vector2(r * 0.5, -r * 1.24), GamePalette.COLOR_OUTLINE, 2.8, true)
	enemy.draw_circle(Vector2(r * 0.52, -r * 1.26), r * 0.16, GamePalette.BEE_COLOR)
	enemy.draw_arc(Vector2(r * 0.52, -r * 1.26), r * 0.16, 0, TAU, 14, GamePalette.COLOR_OUTLINE, 1.6, true)

	# Eye near front (+X).
	var ep := Vector2(r * 0.38, -r * 0.20)
	if enemy.state == Enemy.State.STUNNED:
		bee_eye_x(ep, r * 0.26)
	else:
		bee_eye_normal(ep, r * 0.31)
		if enemy.angry:
			# Angry brow slashing down toward the beak over the eye.
			enemy.draw_line(Vector2(r * 0.10, -r * 0.54), Vector2(r * 0.62, -r * 0.36), GamePalette.COLOR_OUTLINE, 3.2, true)
		if enemy.state == Enemy.State.CHASE:
			enemy.draw_line(Vector2(r * 0.16, -r * 0.46), Vector2(r * 0.58, -r * 0.28), GamePalette.COLOR_OUTLINE, 2.8, true)
			enemy.draw_circle(Vector2(r * 0.32, r * 0.16), r * 0.18, GamePalette.COLOR_ENEMY_CHASE_CHEEK)

	# Tiny mouth at front (frown when enemy.angry).
	if enemy.state == Enemy.State.STUNNED:
		enemy.draw_polyline(PackedVector2Array([Vector2(r * 0.76, r * 0.22), Vector2(r * 0.86, r * 0.16), Vector2(r * 0.94, r * 0.24)]), GamePalette.COLOR_OUTLINE, 1.8, true)
	elif enemy.angry:
		enemy.draw_polyline(PackedVector2Array([Vector2(r * 0.62, r * 0.32), Vector2(r * 0.78, r * 0.22), Vector2(r * 0.94, r * 0.32)]), GamePalette.COLOR_OUTLINE, 2.2, true)
	else:
		enemy.draw_arc(Vector2(r * 0.76, r * 0.08), r * 0.16, 0.2, PI * 0.75, 10, GamePalette.COLOR_OUTLINE, 1.8, true)

func draw_front_bee(r: float, col: Color) -> void:
	# Two antennae (unrotated, symmetric) drawn behind body.
	for sx in [-1.0, 1.0]:
		enemy.draw_line(Vector2(sx * r * 0.3, -r * 0.8), Vector2(sx * r * 0.52, -r * 1.24), GamePalette.COLOR_OUTLINE, 2.6, true)
		enemy.draw_circle(Vector2(sx * r * 0.54, -r * 1.26), r * 0.16, GamePalette.BEE_COLOR)
		enemy.draw_arc(Vector2(sx * r * 0.54, -r * 1.26), r * 0.16, 0, TAU, 14, GamePalette.COLOR_OUTLINE, 1.6, true)

	var step_a := cos(enemy.walk_phase) * 1.8 if enemy.moving and enemy.state != Enemy.State.STUNNED else 0.0
	bee_foot(Vector2(-r * 0.36, r * 0.98 - step_a), r * 0.3)
	bee_foot(Vector2(r * 0.36, r * 0.98 + step_a), r * 0.3)

	# Side nubs / wings left & right.
	GameDrawing.draw_ellipse(enemy, Vector2(-r * 0.96, r * 0.06), Vector2(r * 0.22, r * 0.38), GamePalette.COLOR_ENEMY_WING_FRONT, GamePalette.COLOR_OUTLINE, 1.6, -0.2, 16)
	GameDrawing.draw_ellipse(enemy, Vector2(r * 0.96, r * 0.06), Vector2(r * 0.22, r * 0.38), GamePalette.COLOR_ENEMY_WING_FRONT, GamePalette.COLOR_OUTLINE, 1.6, 0.2, 16)

	# Body.
	GameDrawing.outlined_polygon(enemy, GameDrawing.ellipse_points(Vector2(0, 0), Vector2(r * 1.0, r * 1.0), 0.0, 24), col, GamePalette.COLOR_OUTLINE, 2.3)
	enemy.draw_arc(Vector2(0, -r * 0.05), r * 0.72, -2.5, -1.7, 10, GamePalette.COLOR_ENEMY_BODY_HIGHLIGHT, 2.4, true)

	# Two eyes enemy.facing camera.
	for sx in [-1.0, 1.0]:
		var ep := Vector2(sx * r * 0.33, -r * 0.16)
		if enemy.state == Enemy.State.STUNNED:
			bee_eye_x(ep, r * 0.24)
		else:
			bee_eye_normal(ep, r * 0.28)
			if enemy.angry:
				# Angry brow: rises toward the outer edge, inner end lowered toward the beak.
				enemy.draw_line(Vector2(sx * r * 0.54, -r * 0.52), Vector2(sx * r * 0.14, -r * 0.36), GamePalette.COLOR_OUTLINE, 3.2, true)

		if enemy.state == Enemy.State.CHASE:
			enemy.draw_line(Vector2(sx * r * 0.14, -r * 0.42), Vector2(sx * r * 0.52, -r * 0.26), GamePalette.COLOR_OUTLINE, 2.6, true)
			enemy.draw_circle(Vector2(sx * r * 0.56, r * 0.12), r * 0.15, GamePalette.COLOR_ENEMY_CHASE_CHEEK_FRONT)

	# Mouth / little proboscis beak (frown when enemy.angry).
	if enemy.state == Enemy.State.STUNNED:
		enemy.draw_polyline(PackedVector2Array([Vector2(-r * 0.18, r * 0.26), Vector2(0, r * 0.18), Vector2(r * 0.18, r * 0.26)]), GamePalette.COLOR_OUTLINE, 2.0, true)
	elif enemy.angry:
		enemy.draw_polyline(PackedVector2Array([Vector2(-r * 0.20, r * 0.32), Vector2(0, r * 0.22), Vector2(r * 0.20, r * 0.32)]), GamePalette.COLOR_OUTLINE, 2.4, true)
	else:
		var mouth := PackedVector2Array([Vector2(-r * 0.20, r * 0.20), Vector2(r * 0.20, r * 0.20), Vector2(0, r * 0.36)])
		enemy.draw_colored_polygon(mouth, GamePalette.BEE_SHADE)
		enemy.draw_polyline(PackedVector2Array([mouth[0], mouth[2], mouth[1]]), GamePalette.COLOR_OUTLINE, 1.8, true)

func draw_back_bee(r: float, col: Color) -> void:
	# Moving UP away from camera -> back of head/body: antenna tips peeking behind, NO face.
	for sx in [-1.0, 1.0]:
		enemy.draw_line(Vector2(sx * r * 0.26, -r * 0.82), Vector2(sx * r * 0.34, -r * 1.12), GamePalette.COLOR_OUTLINE, 2.4, true)
		enemy.draw_circle(Vector2(sx * r * 0.35, -r * 1.14), r * 0.14, GamePalette.BEE_COLOR)
		enemy.draw_arc(Vector2(sx * r * 0.35, -r * 1.14), r * 0.14, 0, TAU, 12, GamePalette.COLOR_OUTLINE, 1.5, true)

	var step_a := cos(enemy.walk_phase) * 1.8 if enemy.moving and enemy.state != Enemy.State.STUNNED else 0.0
	bee_foot(Vector2(-r * 0.34, r * 0.98 - step_a), r * 0.3)
	bee_foot(Vector2(r * 0.34, r * 0.98 + step_a), r * 0.3)

	# Side wings peeking at flanks.
	GameDrawing.draw_ellipse(enemy, Vector2(-r * 0.95, r * 0.12), Vector2(r * 0.2, r * 0.34), GamePalette.BEE_SHADE, GamePalette.COLOR_OUTLINE, 1.5, 0.25, 16)
	GameDrawing.draw_ellipse(enemy, Vector2(r * 0.95, r * 0.12), Vector2(r * 0.2, r * 0.34), GamePalette.BEE_SHADE, GamePalette.COLOR_OUTLINE, 1.5, -0.25, 16)

	# Back body.
	GameDrawing.outlined_polygon(enemy, GameDrawing.ellipse_points(Vector2(0, 0), Vector2(r * 1.0, r * 1.0), 0.0, 24), col, GamePalette.COLOR_OUTLINE, 2.3)

	# Bee honey stripes across back: bold horizontal amber bands (clearly NOT a face).
	var band_col := GamePalette.COLOR_ENEMY_ANGRY_BAND if enemy.angry else GamePalette.BEE_SHADE  ## Angry backs flush burnt orange.
	for band_y in [-r * 0.34, r * 0.02, r * 0.38]:
		enemy.draw_line(Vector2(-r * 0.78, band_y), Vector2(r * 0.78, band_y), GamePalette.COLOR_OUTLINE, 7.0, true)
		enemy.draw_line(Vector2(-r * 0.76, band_y), Vector2(r * 0.76, band_y), band_col, 4.4, true)
	# Top-back soft highlight band.
	enemy.draw_line(Vector2(-r * 0.52, -r * 0.64), Vector2(r * 0.52, -r * 0.64), GamePalette.COLOR_ENEMY_BACK_HIGHLIGHT, 3.0, true)
