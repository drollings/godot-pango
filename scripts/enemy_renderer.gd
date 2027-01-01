class_name EnemyRenderer
extends RefCounted

## Bee rendering for Enemy: body by view (side/front/back), spawn telegraph,
## stun stars, and angry/face details. Invoked from Enemy._draw so draw
## commands stay on the enemy item; reads all state from the owning enemy.

var canvas: CanvasItem = null
var model: EnemyDrawModel = null


func configure(p_canvas: CanvasItem, p_model: EnemyDrawModel) -> void:
	canvas = p_canvas
	model = p_model


var _shell: StyleBoxFlat = null  ## Cached spawning-shell style (colors mutated per draw).


func _get_shell() -> StyleBoxFlat:
	if _shell == null:
		_shell = StyleBoxFlat.new()
		_shell.set_border_width_all(2)
		_shell.set_corner_radius_all(7)
	return _shell


func draw_enemy() -> void:
	if canvas == null or model == null or model.dead:
		return
	var cell_px: float = model.cell_size
	var r := cell_px * 0.35

	_draw_telegraph_ring(r)

	var body_col: Color = model.body_color
	if model.state == Enemy.State.CHASE:
		body_col = model.body_color.lerp(GamePalette.ENEMY_CHASE_COLOR, 0.55)
	elif model.state == Enemy.State.STUNNED:
		body_col = model.body_color.lerp(GamePalette.ENEMY_STUN_COLOR, 0.75)
	if model.angry and model.state != Enemy.State.STUNNED:
		body_col = body_col.lerp(GamePalette.COLOR_ENEMY_ANGRY_FLUSH, 0.45)  ## Angry bees flush hot orange.

	# Upright floor shadow.
	GameDrawing.draw_ellipse(canvas, Vector2(0, r * 1.02), Vector2(r * 0.88, r * 0.28), GamePalette.COLOR_ENEMY_SHADOW)

	if model.state == Enemy.State.CHASE:
		var chase_halo := GamePalette.COLOR_ENEMY_CHASE_HALO
		chase_halo.a = 0.25 + 0.15 * sin(model.anim_clock * 12.0)
		canvas.draw_arc(Vector2.ZERO, r + 4.0, 0, TAU, 32, chase_halo, 2.2, true)

	var bob := -absf(sin(model.walk_phase)) * 2.0 if (model.moving and model.state != Enemy.State.STUNNED) else 0.0
	var wob_x := sin(model.anim_clock * 32.0) * 2.2 if model.state == Enemy.State.STUNNED else 0.0
	var origin := Vector2(wob_x, bob)
	var mode: int = model.view_mode

	match mode:
		ObliqueView.View.SIDE:
			var flip := -1.0 if model.facing.x < 0 else 1.0
			canvas.draw_set_transform(origin, 0.0, Vector2(flip, 1.0))
			draw_side_bee(r, body_col)
		ObliqueView.View.FRONT:
			canvas.draw_set_transform(origin, 0.0, Vector2.ONE)
			draw_front_bee(r, body_col)
		ObliqueView.View.BACK:
			canvas.draw_set_transform(origin, 0.0, Vector2.ONE)
			draw_back_bee(r, body_col)

	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if model.state == Enemy.State.STUNNED:
		_draw_stun_stars(r)

	if model.state == Enemy.State.SPAWNING:
		_draw_spawn_shell(r)

	if model.debug_labels:
		canvas.draw_string_outline(GameDrawing.hud_font(), Vector2(0, -r - 18), model.debug_label, HORIZONTAL_ALIGNMENT_CENTER, -1.0, 11, 3, GamePalette.COLOR_DEBUG_OUTLINE)
		canvas.draw_string(GameDrawing.hud_font(), Vector2(0, -r - 18), model.debug_label, HORIZONTAL_ALIGNMENT_CENTER, -1.0, 11, GamePalette.COLOR_HUD_TEXT)


func _draw_telegraph_ring(r: float) -> void:
	if model.state != Enemy.State.SPAWNING:
		return
	var prog := clampf(1.0 - model.time_left / maxf(model.telegraph_total, 0.01), 0.0, 1.0)
	var pulse := 0.6 + 0.4 * sin(model.anim_clock * (10.0 + prog * 22.0))
	var ring_col := GamePalette.COLOR_ENEMY_TELEGRAPH_RING
	ring_col.g = 0.78 - 0.25 * (1.0 - prog)
	ring_col.a = 0.55 + 0.35 * pulse
	canvas.draw_arc(Vector2.ZERO, r + 6.0, 0, TAU, 32, GamePalette.COLOR_ENEMY_RING_DARK, 4.5, true)
	canvas.draw_arc(Vector2.ZERO, r + 6.0, -PI * 0.5, -PI * 0.5 + TAU * maxf(0.04, prog), 36, ring_col, 3.2, true)


func _draw_stun_stars(r: float) -> void:
	var star_alpha := clampf(model.time_left, 0.0, 1.0)
	var halo_col := GamePalette.COLOR_ENEMY_STUN_HALO
	halo_col.a = 0.45 * star_alpha
	canvas.draw_arc(Vector2(0, -r * 0.1), r + 3.0, 0, TAU, 28, halo_col, 1.6, true)
	for i in range(3):
		var a: float = model.anim_clock * 6.0 + float(i) * TAU / 3.0
		var sp := Vector2(cos(a) * (r * 0.85), -r * 1.22 + sin(a) * 3.5)
		var star_col := GamePalette.COLOR_GOLD_SHARD
		star_col.a = star_alpha
		canvas.draw_colored_polygon(GameDrawing.star_points(sp, 4.5, 4.5 * 0.28 * sqrt(2.0), 4, -PI * 0.5), star_col)


func _draw_spawn_shell(r: float) -> void:
	var prog := clampf(1.0 - model.time_left / maxf(model.telegraph_total, 0.01), 0.0, 1.0)
	var flash := 0.55 + 0.4 * sin(model.anim_clock * (14.0 + prog * 24.0))
	var shell := _get_shell()
	var shell_bg := GamePalette.COLOR_ENEMY_SHELL_BG
	shell_bg.a = 0.35 + 0.22 * flash
	shell.bg_color = shell_bg
	shell.border_color = GamePalette.COLOR_ENEMY_SHELL_BORDER
	canvas.draw_style_box(shell, Rect2(-r * 1.05, -r * 1.15, r * 2.1, r * 2.2))
	if prog > 0.3:
		canvas.draw_polyline(PackedVector2Array([Vector2(-r * 0.8, -r * 0.8), Vector2(-r * 0.1, -r * 0.15), Vector2(-r * 0.35, r * 0.55)]), GamePalette.COLOR_ENEMY_SHELL_CRACK, 2.2, true)
	if prog > 0.6:
		canvas.draw_polyline(PackedVector2Array([Vector2(r * 0.7, -r * 0.9), Vector2(r * 0.1, r * 0.05), Vector2(r * 0.6, r * 0.7)]), GamePalette.COLOR_ENEMY_SHELL_CRACK, 2.2, true)


func bee_foot(p: Vector2, rx: float) -> void:
	GameDrawing.draw_ellipse(canvas, p, Vector2(rx, rx * 0.58), GamePalette.BEE_SHADE, GamePalette.COLOR_OUTLINE, 1.5, 0.0, 14)


func bee_eye_normal(p: Vector2, rad: float) -> void:
	canvas.draw_circle(p, rad, GamePalette.COLOR_OUTLINE)
	canvas.draw_circle(p, rad - 1.4, GamePalette.COLOR_ENEMY_EYE_CREAM)
	canvas.draw_circle(p + Vector2(rad * 0.12, rad * 0.06), rad * 0.52, GamePalette.COLOR_ENEMY_PUPIL)
	canvas.draw_circle(p + Vector2(-rad * 0.05, -rad * 0.25), rad * 0.18, Color.WHITE)


func bee_eye_x(p: Vector2, sz: float) -> void:
	canvas.draw_circle(p, sz * 1.15, GamePalette.COLOR_OUTLINE)
	canvas.draw_circle(p, sz, GamePalette.COLOR_ENEMY_EYE_CREAM)
	canvas.draw_line(p + Vector2(-sz * 0.55, -sz * 0.55), p + Vector2(sz * 0.55, sz * 0.55), GamePalette.COLOR_OUTLINE, 2.0, true)
	canvas.draw_line(p + Vector2(sz * 0.55, -sz * 0.55), p + Vector2(-sz * 0.55, sz * 0.55), GamePalette.COLOR_OUTLINE, 2.0, true)


func draw_side_bee(r: float, col: Color) -> void:
	# Drawn model.facing +X (mirrored for -X).
	var step_off := sin(model.walk_phase) * 3.6 if model.moving and model.state != Enemy.State.STUNNED else 0.0
	bee_foot(Vector2(-r * 0.25 - step_off, r * 0.98), r * 0.3)
	bee_foot(Vector2(r * 0.30 + step_off, r * 0.98), r * 0.3)

	# Back antenna behind head silhouette.
	canvas.draw_line(Vector2(-r * 0.15, -r * 0.78), Vector2(-r * 0.35, -r * 1.18), GamePalette.COLOR_OUTLINE, 2.6, true)
	canvas.draw_circle(Vector2(-r * 0.35, -r * 1.2), r * 0.14, GamePalette.BEE_SHADE)
	canvas.draw_arc(Vector2(-r * 0.35, -r * 1.2), r * 0.14, 0, TAU, 14, GamePalette.COLOR_OUTLINE, 1.6, true)

	# Cream-yellow body (upright oval).
	GameDrawing.draw_ellipse(canvas, Vector2(0, 0), Vector2(r * 0.98, r * 0.98), col, GamePalette.COLOR_OUTLINE, 2.3, 0.0, 24)
	# Rear golden shade crescent.
	GameDrawing.draw_ellipse(canvas, Vector2(-r * 0.46, r * 0.2), Vector2(r * 0.36, r * 0.58), GamePalette.BEE_SHADE.lerp(col, 0.35))

	# Side wing on flank (flutters gently).
	var wing_y := sin(model.anim_clock * 24.0) * 2.0 if model.moving and model.state != Enemy.State.STUNNED else 0.0
	GameDrawing.draw_ellipse(canvas, Vector2(-r * 0.28, -r * 0.05 + wing_y), Vector2(r * 0.42, r * 0.24), GamePalette.COLOR_ENEMY_WING, GamePalette.COLOR_OUTLINE, 1.6, -0.25, 18)

	# Front antenna leaning forward.
	canvas.draw_line(Vector2(r * 0.22, -r * 0.82), Vector2(r * 0.5, -r * 1.24), GamePalette.COLOR_OUTLINE, 2.8, true)
	canvas.draw_circle(Vector2(r * 0.52, -r * 1.26), r * 0.16, GamePalette.BEE_COLOR)
	canvas.draw_arc(Vector2(r * 0.52, -r * 1.26), r * 0.16, 0, TAU, 14, GamePalette.COLOR_OUTLINE, 1.6, true)

	# Eye near front (+X).
	var ep := Vector2(r * 0.38, -r * 0.20)
	if model.state == Enemy.State.STUNNED:
		bee_eye_x(ep, r * 0.26)
	else:
		bee_eye_normal(ep, r * 0.31)
		if model.angry:
			# Angry brow slashing down toward the beak over the eye.
			canvas.draw_line(Vector2(r * 0.10, -r * 0.54), Vector2(r * 0.62, -r * 0.36), GamePalette.COLOR_OUTLINE, 3.2, true)
		if model.state == Enemy.State.CHASE:
			canvas.draw_line(Vector2(r * 0.16, -r * 0.46), Vector2(r * 0.58, -r * 0.28), GamePalette.COLOR_OUTLINE, 2.8, true)
			canvas.draw_circle(Vector2(r * 0.32, r * 0.16), r * 0.18, GamePalette.COLOR_ENEMY_CHASE_CHEEK)

	# Tiny mouth at front (frown when model.angry).
	if model.state == Enemy.State.STUNNED:
		canvas.draw_polyline(PackedVector2Array([Vector2(r * 0.76, r * 0.22), Vector2(r * 0.86, r * 0.16), Vector2(r * 0.94, r * 0.24)]), GamePalette.COLOR_OUTLINE, 1.8, true)
	elif model.angry:
		canvas.draw_polyline(PackedVector2Array([Vector2(r * 0.62, r * 0.32), Vector2(r * 0.78, r * 0.22), Vector2(r * 0.94, r * 0.32)]), GamePalette.COLOR_OUTLINE, 2.2, true)
	else:
		canvas.draw_arc(Vector2(r * 0.76, r * 0.08), r * 0.16, 0.2, PI * 0.75, 10, GamePalette.COLOR_OUTLINE, 1.8, true)


func draw_front_bee(r: float, col: Color) -> void:
	# Two antennae (unrotated, symmetric) drawn behind body.
	for sx in [-1.0, 1.0]:
		canvas.draw_line(Vector2(sx * r * 0.3, -r * 0.8), Vector2(sx * r * 0.52, -r * 1.24), GamePalette.COLOR_OUTLINE, 2.6, true)
		canvas.draw_circle(Vector2(sx * r * 0.54, -r * 1.26), r * 0.16, GamePalette.BEE_COLOR)
		canvas.draw_arc(Vector2(sx * r * 0.54, -r * 1.26), r * 0.16, 0, TAU, 14, GamePalette.COLOR_OUTLINE, 1.6, true)

	var step_a := cos(model.walk_phase) * 1.8 if model.moving and model.state != Enemy.State.STUNNED else 0.0
	bee_foot(Vector2(-r * 0.36, r * 0.98 - step_a), r * 0.3)
	bee_foot(Vector2(r * 0.36, r * 0.98 + step_a), r * 0.3)

	# Side nubs / wings left & right.
	GameDrawing.draw_ellipse(canvas, Vector2(-r * 0.96, r * 0.06), Vector2(r * 0.22, r * 0.38), GamePalette.COLOR_ENEMY_WING_FRONT, GamePalette.COLOR_OUTLINE, 1.6, -0.2, 16)
	GameDrawing.draw_ellipse(canvas, Vector2(r * 0.96, r * 0.06), Vector2(r * 0.22, r * 0.38), GamePalette.COLOR_ENEMY_WING_FRONT, GamePalette.COLOR_OUTLINE, 1.6, 0.2, 16)

	# Body.
	GameDrawing.draw_ellipse(canvas, Vector2(0, 0), Vector2(r * 1.0, r * 1.0), col, GamePalette.COLOR_OUTLINE, 2.3, 0.0, 24)
	canvas.draw_arc(Vector2(0, -r * 0.05), r * 0.72, -2.5, -1.7, 10, GamePalette.COLOR_ENEMY_BODY_HIGHLIGHT, 2.4, true)

	# Two eyes model.facing camera.
	for sx in [-1.0, 1.0]:
		var ep := Vector2(sx * r * 0.33, -r * 0.16)
		if model.state == Enemy.State.STUNNED:
			bee_eye_x(ep, r * 0.24)
		else:
			bee_eye_normal(ep, r * 0.28)
			if model.angry:
				# Angry brow: rises toward the outer edge, inner end lowered toward the beak.
				canvas.draw_line(Vector2(sx * r * 0.54, -r * 0.52), Vector2(sx * r * 0.14, -r * 0.36), GamePalette.COLOR_OUTLINE, 3.2, true)

		if model.state == Enemy.State.CHASE:
			canvas.draw_line(Vector2(sx * r * 0.14, -r * 0.42), Vector2(sx * r * 0.52, -r * 0.26), GamePalette.COLOR_OUTLINE, 2.6, true)
			canvas.draw_circle(Vector2(sx * r * 0.56, r * 0.12), r * 0.15, GamePalette.COLOR_ENEMY_CHASE_CHEEK_FRONT)

	# Mouth / little proboscis beak (frown when model.angry).
	if model.state == Enemy.State.STUNNED:
		canvas.draw_polyline(PackedVector2Array([Vector2(-r * 0.18, r * 0.26), Vector2(0, r * 0.18), Vector2(r * 0.18, r * 0.26)]), GamePalette.COLOR_OUTLINE, 2.0, true)
	elif model.angry:
		canvas.draw_polyline(PackedVector2Array([Vector2(-r * 0.20, r * 0.32), Vector2(0, r * 0.22), Vector2(r * 0.20, r * 0.32)]), GamePalette.COLOR_OUTLINE, 2.4, true)
	else:
		var mouth := PackedVector2Array([Vector2(-r * 0.20, r * 0.20), Vector2(r * 0.20, r * 0.20), Vector2(0, r * 0.36)])
		canvas.draw_colored_polygon(mouth, GamePalette.BEE_SHADE)
		canvas.draw_polyline(PackedVector2Array([mouth[0], mouth[2], mouth[1]]), GamePalette.COLOR_OUTLINE, 1.8, true)


func draw_back_bee(r: float, col: Color) -> void:
	# Moving UP away from camera -> back of head/body: antenna tips peeking behind, NO face.
	for sx in [-1.0, 1.0]:
		canvas.draw_line(Vector2(sx * r * 0.26, -r * 0.82), Vector2(sx * r * 0.34, -r * 1.12), GamePalette.COLOR_OUTLINE, 2.4, true)
		canvas.draw_circle(Vector2(sx * r * 0.35, -r * 1.14), r * 0.14, GamePalette.BEE_COLOR)
		canvas.draw_arc(Vector2(sx * r * 0.35, -r * 1.14), r * 0.14, 0, TAU, 12, GamePalette.COLOR_OUTLINE, 1.5, true)

	var step_a := cos(model.walk_phase) * 1.8 if model.moving and model.state != Enemy.State.STUNNED else 0.0
	bee_foot(Vector2(-r * 0.34, r * 0.98 - step_a), r * 0.3)
	bee_foot(Vector2(r * 0.34, r * 0.98 + step_a), r * 0.3)

	# Side wings peeking at flanks.
	GameDrawing.draw_ellipse(canvas, Vector2(-r * 0.95, r * 0.12), Vector2(r * 0.2, r * 0.34), GamePalette.BEE_SHADE, GamePalette.COLOR_OUTLINE, 1.5, 0.25, 16)
	GameDrawing.draw_ellipse(canvas, Vector2(r * 0.95, r * 0.12), Vector2(r * 0.2, r * 0.34), GamePalette.BEE_SHADE, GamePalette.COLOR_OUTLINE, 1.5, -0.25, 16)

	# Back body.
	GameDrawing.draw_ellipse(canvas, Vector2(0, 0), Vector2(r * 1.0, r * 1.0), col, GamePalette.COLOR_OUTLINE, 2.3, 0.0, 24)

	# Bee honey stripes across back: bold horizontal amber bands (clearly NOT a face).
	var band_col := GamePalette.COLOR_ENEMY_ANGRY_BAND if model.angry else GamePalette.BEE_SHADE  ## Angry backs flush burnt orange.
	for band_y in [-r * 0.34, r * 0.02, r * 0.38]:
		canvas.draw_line(Vector2(-r * 0.78, band_y), Vector2(r * 0.78, band_y), GamePalette.COLOR_OUTLINE, 7.0, true)
		canvas.draw_line(Vector2(-r * 0.76, band_y), Vector2(r * 0.76, band_y), band_col, 4.4, true)
	# Top-back soft highlight band.
	canvas.draw_line(Vector2(-r * 0.52, -r * 0.64), Vector2(r * 0.52, -r * 0.64), GamePalette.COLOR_ENEMY_BACK_HIGHLIGHT, 3.0, true)
