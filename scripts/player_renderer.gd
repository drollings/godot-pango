class_name PlayerRenderer
extends RefCounted

## Pango drawing subsystem: oblique SIDE / FRONT / BACK views, peck lean,
## slow-push lunge, invulnerability rings, and the death animation timeline.
## Invoked from Player._draw so draw commands stay on the player item; reads
## all state from the owning player.

var player = null  ## Owning Player (untyped to avoid a cyclic class reference).

func draw_player() -> void:
	if player == null or player.board == null:
		return
	var cell_px: float = float(player.board.cell_size)
	var r := cell_px * 0.34

	if not player.dying and player.invuln_timer > 0.0 and fmod(player.invuln_timer, 0.16) < 0.075:
		player.draw_arc(Vector2.ZERO, r + 3.0, 0, TAU, 28, GamePalette.COLOR_PLAYER_INVULN_ARC, 2.0, true)
		_draw_invuln_ring(r)
		return
	if player.dying:
		_draw_death(r)
		return

	# Soft floor shadow (upright screen-space ellipse).
	GameDrawing.draw_ellipse(player, Vector2(0, r * 1.02), Vector2(r * 0.85, r * 0.3), GamePalette.COLOR_PLAYER_SHADOW)

	var bob: float = -absf(sin(player.walk_phase)) * 2.2 if player.moving else 0.0
	var push_lunge: float = sin(player.push_anim_timer / GameTuning.PUSH_ANIM_DURATION * PI) * 3.0 if player.push_anim_timer > 0.0 else 0.0
	# Peck: the BODY leans forward toward the target block — head/upper body
	# shifts forward (feet stay planted, beak shape unchanged; it does not grow).
	var peck_ext := _current_peck_ext()
	var peck_jab := peck_ext * 2.5
	var lean := peck_ext * r * 0.34
	var mode: int = player.get_view_mode()

	match mode:
		ObliqueView.View.SIDE:
			var flip: float = -1.0 if player.facing.x < 0 else 1.0
			# Pure horizontal mirror (unrotated vertical axis).
			player.draw_set_transform(Vector2((push_lunge + peck_jab) * flip, bob), 0.0, Vector2(flip, 1.0))
			_draw_side(r, lean)
		ObliqueView.View.FRONT:
			player.draw_set_transform(Vector2(0, bob + peck_jab), 0.0, Vector2(1.0 + (0.08 if player.push_anim_timer > 0.0 else 0.0), 1.0))
			_draw_front(r, push_lunge, lean)
		ObliqueView.View.BACK:
			player.draw_set_transform(Vector2(0, bob - peck_jab), 0.0, Vector2(1.0, 1.0))
			_draw_back(r, lean)

	player.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if player.invuln_timer > 0.0:
		_draw_invuln_ring(r)

	if player.services != null and player.services.is_debug_hud():
		var fpx: Vector2 = Vector2(player.facing) * (r + 8.0)
		player.draw_line(Vector2.ZERO, fpx, GamePalette.COLOR_HUD_ACCENT, 2.0, true)

func _draw_foot_px(pos: Vector2, rx: float, ry: float) -> void:
	GameDrawing.draw_ellipse(player, pos, Vector2(rx, ry), GamePalette.COLOR_PANGO_BEAK, GamePalette.COLOR_PLAYER_LINE, 1.6, 0.0, 16)

func _draw_side(r: float, lean: float = 0.0) -> void:
	# lean = forward (local +X) shift of head/upper body during a peck; feet/tail planted.
	# Drawn facing +X (right); mirrored horizontally for left.
	var step_off: float = sin(player.walk_phase) * 3.6 if player.moving else 0.0
	# Little pale-yellow tail tuft at the back (-X) — signature Pango.jpg yellow tail accent.
	var tail := PackedVector2Array([
		Vector2(-r * 0.88, r * 0.35),
		Vector2(-r * 1.18, r * 0.72),
		Vector2(-r * 0.72, r * 0.82),
	])
	player.draw_colored_polygon(tail, GamePalette.COLOR_PANGO_BEAK)
	player.draw_polyline(PackedVector2Array([tail[0], tail[1], tail[2]]), GamePalette.COLOR_PLAYER_LINE, 1.5, true)

	# Feet along bottom (stepping forward/back along X).
	_draw_foot_px(Vector2(-r * 0.22 - step_off, r * 0.98), r * 0.34, r * 0.17)
	_draw_foot_px(Vector2(r * 0.30 + step_off, r * 0.98), r * 0.34, r * 0.17)

	# Plump teardrop body (rounded head/belly, upright).
	var body_pts := GameDrawing.ellipse_points(Vector2(lean * 0.55, -r * 0.04), Vector2(r * 0.98, r * 1.04), 0.0, 26)
	GameDrawing.outlined_polygon(player, body_pts, GamePalette.COLOR_PANGO_GREEN, GamePalette.COLOR_PANGO_OUTLINE, 2.4)
	# Lighter upper-left sheen on head.
	player.draw_arc(Vector2(-r * 0.12 + lean * 0.55, -r * 0.15), r * 0.66, -2.5, -1.3, 12, GamePalette.COLOR_PANGO_LIGHT, 2.4, true)
	# Belly shade on rear-lower side.
	GameDrawing.draw_ellipse(player, Vector2(-r * 0.38 + lean * 0.45, r * 0.3), Vector2(r * 0.42, r * 0.46), GamePalette.COLOR_PANGO_DARK)

	# Flipper on side (swings with walk, thrusts forward on push).
	var f_ext := push_lunge_val() * 1.4
	if player.push_block_ref != null:
		f_ext += 5.0
	var flipper_c: Vector2 = Vector2(-r * 0.05 + f_ext + lean * 0.7, r * 0.22 + (sin(player.walk_phase) * 1.8 if player.moving else 0.0))
	GameDrawing.draw_ellipse(player, flipper_c, Vector2(r * 0.36, r * 0.2), GamePalette.COLOR_PANGO_DARK, GamePalette.COLOR_PANGO_OUTLINE, 1.6, 0.25, 16)

	# Big eye (side profile -> single large eye) with a large cartoony round pupil.
	var eye_p := Vector2(r * 0.34 + lean, -r * 0.30)
	player.draw_circle(eye_p, r * 0.39, GamePalette.COLOR_PANGO_OUTLINE)
	player.draw_circle(eye_p, r * 0.32, GamePalette.COLOR_PANGO_BELLY)
	var pupil_c := eye_p + Vector2(r * 0.07, r * 0.02)
	var pupil_r := r * 0.19
	player.draw_circle(pupil_c, pupil_r, GamePalette.COLOR_PLAYER_PUPIL)
	player.draw_circle(pupil_c + Vector2(-pupil_r * 0.35, -pupil_r * 0.4), maxf(1.6, pupil_r * 0.32), Color.WHITE)

	# Warm yellow beak pointing forward (+X), opens on shove.
	var open_amt := push_lunge_val() * 1.4
	var b_base_x := r * 0.86 + lean  # shifted with the leaning head; beak length unchanged
	var tip_x: float = r * (1.44 if player.push_anim_timer <= 0.0 else 1.52) + lean
	var top_pt := Vector2(b_base_x, -r * 0.10 - open_amt)
	var bot_pt := Vector2(b_base_x, r * 0.20 + open_amt * 0.6)
	var beak := PackedVector2Array([top_pt, bot_pt, Vector2(tip_x, r * 0.05)])
	player.draw_colored_polygon(beak, GamePalette.COLOR_PANGO_BEAK)
	player.draw_polyline(PackedVector2Array([top_pt, Vector2(tip_x, r * 0.05), bot_pt]), GamePalette.COLOR_PLAYER_LINE, 1.8, true)

func push_lunge_val() -> float:
	if player == null:
		return 0.0
	return sin(player.push_anim_timer / GameTuning.PUSH_ANIM_DURATION * PI) if player.push_anim_timer > 0.0 else 0.0

func _draw_front(r: float, _push_lunge: float = 0.0, lean: float = 0.0) -> void:
	# lean = downward (toward viewer/block) shift of head/upper body during a peck.
	# Feet at bottom left/right, stepping slightly in/out with walk.
	var step_a: float = cos(player.walk_phase) * 1.8 if player.moving else 0.0
	_draw_foot_px(Vector2(-r * 0.40, r * 0.98 - step_a), r * 0.32, r * 0.17)
	_draw_foot_px(Vector2(r * 0.40, r * 0.98 + step_a), r * 0.32, r * 0.17)

	# Flippers on left & right sides.
	var flap: float = sin(player.walk_phase) * 0.15 if player.moving else 0.0
	var push_out := push_lunge_val() * 3.5
	GameDrawing.draw_ellipse(player, Vector2(-r * 0.96 - push_out * 0.3, r * 0.10 + lean * 0.5), Vector2(r * 0.22, r * 0.46), GamePalette.COLOR_PANGO_DARK, GamePalette.COLOR_PANGO_OUTLINE, 1.8, -0.35 - flap, 16)
	GameDrawing.draw_ellipse(player, Vector2(r * 0.96 + push_out * 0.3, r * 0.10 + lean * 0.5), Vector2(r * 0.22, r * 0.46), GamePalette.COLOR_PANGO_DARK, GamePalette.COLOR_PANGO_OUTLINE, 1.8, 0.35 + flap, 16)

	# Plump round body.
	var body_pts := GameDrawing.ellipse_points(Vector2(0, -r * 0.04 + lean * 0.55), Vector2(r * 1.0, r * 1.04), 0.0, 26)
	GameDrawing.outlined_polygon(player, body_pts, GamePalette.COLOR_PANGO_GREEN, GamePalette.COLOR_PANGO_OUTLINE, 2.4)
	player.draw_arc(Vector2(-r * 0.08, -r * 0.12 + lean * 0.55), r * 0.7, -2.5, -1.2, 14, GamePalette.COLOR_PANGO_LIGHT, 2.6, true)
	# Subtle lighter lower chest patch.
	GameDrawing.draw_ellipse(player, Vector2(0, r * 0.34 + lean * 0.5), Vector2(r * 0.62, r * 0.44), GamePalette.COLOR_PANGO_DARK.lerp(GamePalette.COLOR_PANGO_GREEN, 0.45))

	# Two big eyes with pale-yellow rings (toward camera), large cartoony round pupils.
	for sx in [-1.0, 1.0]:
		var ep := Vector2(sx * r * 0.35, -r * 0.24 + lean)
		player.draw_circle(ep, r * 0.33, GamePalette.COLOR_PANGO_OUTLINE)
		player.draw_circle(ep, r * 0.27, GamePalette.COLOR_PANGO_BELLY)
		var pupil_c := ep + Vector2(0.0, r * 0.03)
		var pupil_r := r * 0.165
		player.draw_circle(pupil_c, pupil_r, GamePalette.COLOR_PLAYER_PUPIL)
		player.draw_circle(pupil_c + Vector2(-pupil_r * 0.35, -pupil_r * 0.4), maxf(1.5, pupil_r * 0.32), Color.WHITE)

	# Beak pointing down toward camera (opens on push).
	var open_y := push_lunge_val() * 2.5
	var beak := PackedVector2Array([
		Vector2(-r * 0.30, r * 0.04 - open_y * 0.4 + lean),
		Vector2(r * 0.30, r * 0.04 - open_y * 0.4 + lean),
		Vector2(0, r * 0.36 + open_y + lean),
	])
	player.draw_colored_polygon(beak, GamePalette.COLOR_PANGO_BEAK)
	player.draw_polyline(PackedVector2Array([beak[0], beak[2], beak[1]]), GamePalette.COLOR_PLAYER_LINE, 1.8, true)

func _draw_back(r: float, lean: float = 0.0) -> void:
	# lean = upward (away from viewer/block) shift of head/upper body during a peck.
	# Moving UP away from camera -> back of head & body, NO eyes, NO beak.
	var step_a: float = cos(player.walk_phase) * 1.8 if player.moving else 0.0
	_draw_foot_px(Vector2(-r * 0.38, r * 0.98 - step_a), r * 0.32, r * 0.17)
	_draw_foot_px(Vector2(r * 0.38, r * 0.98 + step_a), r * 0.32, r * 0.17)

	# Side flippers seen from behind.
	GameDrawing.draw_ellipse(player, Vector2(-r * 0.95, r * 0.12 - lean * 0.5), Vector2(r * 0.21, r * 0.44), GamePalette.COLOR_PANGO_DARK, GamePalette.COLOR_PANGO_OUTLINE, 1.8, 0.28, 16)
	GameDrawing.draw_ellipse(player, Vector2(r * 0.95, r * 0.12 - lean * 0.5), Vector2(r * 0.21, r * 0.44), GamePalette.COLOR_PANGO_DARK, GamePalette.COLOR_PANGO_OUTLINE, 1.8, -0.28, 16)

	# Round green back body with back highlight and soft back-of-head crest tufts.
	var body_pts := GameDrawing.ellipse_points(Vector2(0, -r * 0.04 - lean * 0.55), Vector2(r * 1.0, r * 1.04), 0.0, 26)
	GameDrawing.outlined_polygon(player, body_pts, GamePalette.COLOR_PANGO_GREEN, GamePalette.COLOR_PANGO_OUTLINE, 2.4)
	# Subtle darker back panel curve.
	player.draw_arc(Vector2(0, r * 0.1 - lean * 0.55), r * 0.62, 0.35, PI - 0.35, 16, GamePalette.COLOR_PANGO_DARK, 3.0, true)
	# Top crest tufts on back of head.
	for tx in [-r * 0.26, 0.0, r * 0.26]:
		var tuft := PackedVector2Array([
			Vector2(tx - r * 0.14, -r * 0.86 - lean),
			Vector2(tx * 1.15, -r * 1.18 - lean),
			Vector2(tx + r * 0.14, -r * 0.86 - lean),
		])
		player.draw_colored_polygon(tuft, GamePalette.COLOR_PANGO_GREEN)
		player.draw_polyline(PackedVector2Array([tuft[0], tuft[1], tuft[2]]), GamePalette.COLOR_PANGO_OUTLINE, 2.0, true)

	# Signature pale-yellow tail patch at lower back (nod to Pango.jpg tail/leg).
	var tail := PackedVector2Array([
		Vector2(-r * 0.16, r * 0.55 - lean * 0.45),
		Vector2(r * 0.16, r * 0.55 - lean * 0.45),
		Vector2(r * 0.30, r * 0.86 - lean * 0.45),
		Vector2(-r * 0.04, r * 0.86 - lean * 0.45),
	])
	player.draw_colored_polygon(tail, GamePalette.COLOR_PANGO_BEAK)
	player.draw_polyline(PackedVector2Array([tail[0], tail[1], tail[2], tail[3]]), GamePalette.COLOR_PLAYER_LINE, 1.4, true)

func _current_peck_ext() -> float:
	if player == null or player.peck_anim_timer <= 0.0:
		return 0.0
	var prog := 1.0 - clampf(player.peck_anim_timer / GameTuning.PECK_ANIM_DURATION, 0.0, 1.0)
	return sin(clampf(prog * 1.35, 0.0, 1.0) * PI)

func _draw_invuln_ring(r: float) -> void:
	var pulse := 0.5 + 0.5 * sin(player.invuln_timer * 18.0)
	var ring_col := GamePalette.COLOR_PLAYER_INVULN_RING
	ring_col.a = 0.28 + 0.25 * pulse
	player.draw_arc(Vector2.ZERO, r + 4.5, 0, TAU, 32, ring_col, 1.8, true)

func _draw_death(r: float) -> void:
	# Death pose drawn like the FRONT view (facing the viewer): round body,
	# feet/flippers/chest and an agape beak — dominated by two BIG BULGING eyes
	# of irregular, asymmetric sizes that pulse/wobble independently.
	# Timeline (RESPAWN_DELAY total): he just got STUNG, so first a little
	# startled JUMP — quick hop up, then falling back down past rest — at full
	# opacity for a quarter second; then he keeps sinking downward at full
	# opacity, finally fading out only in the last 0.2 seconds. The silly eye
	# animation below is driven by absolute death_anim_time, so the pulsing /
	# wandering pupils run CONTINUOUSLY through jump, sink, and fade.
	var t: float = player.death_anim_time
	var bounce_off := 0.0
	var alpha := 1.0
	if t < GameTuning.DEATH_BOUNCE_DURATION:
		var bounce_prog := clampf(t / GameTuning.DEATH_BOUNCE_DURATION, 0.0, 1.0)
		# Asymmetric hop: pow<1 peaks early (fast jump up, slower fall back down).
		bounce_off = -sin(PI * pow(bounce_prog, 0.8)) * r * 0.45
	else:
		# Opacity holds at 1.0 until the final DEATH_FADE_TAIL_DURATION seconds,
		# then fades linearly to 0 exactly as the animation (and respawn) ends.
		alpha = clampf((GameTuning.RESPAWN_DELAY - t) / GameTuning.DEATH_FADE_TAIL_DURATION, 0.0, 1.0)
	if alpha <= 0.0:
		return
	var rise := bounce_off + maxf(0.0, t - GameTuning.DEATH_BOUNCE_DURATION) * 8.0  # settle/sink down through the post-bounce phase
	var body_col := GamePalette.COLOR_PANGO_GREEN
	body_col.a = alpha
	var dark_col := GamePalette.COLOR_PANGO_DARK
	dark_col.a = alpha
	var outline_col := GamePalette.COLOR_PANGO_OUTLINE
	outline_col.a = alpha
	var beak_col := GamePalette.COLOR_PANGO_BEAK
	beak_col.a = alpha
	var belly_col := GamePalette.COLOR_PANGO_BELLY
	belly_col.a = alpha

	# Feet planted at the bottom (front view), fading with the body.
	GameDrawing.draw_ellipse(player, Vector2(-r * 0.40, r * 0.98 + rise), Vector2(r * 0.32, r * 0.17), beak_col, outline_col, 1.6, 0.0, 16)
	GameDrawing.draw_ellipse(player, Vector2(r * 0.40, r * 0.98 + rise), Vector2(r * 0.32, r * 0.17), beak_col, outline_col, 1.6, 0.0, 16)
	# Flippers at the sides.
	GameDrawing.draw_ellipse(player, Vector2(-r * 0.96, r * 0.10 + rise), Vector2(r * 0.22, r * 0.46), dark_col, outline_col, 1.8, -0.35, 16)
	GameDrawing.draw_ellipse(player, Vector2(r * 0.96, r * 0.10 + rise), Vector2(r * 0.22, r * 0.46), dark_col, outline_col, 1.8, 0.35, 16)
	# Plump round front body, swelling slightly as it fades.
	var body_pts := GameDrawing.ellipse_points(Vector2(0, -r * 0.04 + rise), Vector2(r * 1.0 * (1.0 + t * 0.15), r * 1.04), 0.0, 26)
	GameDrawing.outlined_polygon(player, body_pts, body_col, outline_col, 2.4)
	var chest_col := GamePalette.COLOR_PANGO_DARK.lerp(GamePalette.COLOR_PANGO_GREEN, 0.45)
	chest_col.a = alpha
	GameDrawing.draw_ellipse(player, Vector2(0, r * 0.34 + rise), Vector2(r * 0.62, r * 0.44), chest_col)

	# BIG BULGING EYES — deliberately irregular: different centers, heights and base
	# sizes, each pulsing at its own rate, pupils blown wide and wandering apart.
	var eye_defs := [
		# [center_offset, base_radius_factor, pulse_rate, pulse_phase, pupil_drift]
		[Vector2(-r * 0.38, -r * 0.28 + rise), 0.44, 11.0, 0.0, Vector2(-0.10, -0.06)],
		[Vector2(r * 0.30, -r * 0.17 + rise), 0.27, 15.7, 1.3, Vector2(0.12, 0.08)],
	]
	for ed in eye_defs:
		var ec: Vector2 = ed[0]
		var erad: float = r * float(ed[1]) * (1.0 + 0.14 * sin(t * float(ed[2]) + float(ed[3])))
		player.draw_circle(ec, erad + 2.0, outline_col)
		player.draw_circle(ec, erad, belly_col)
		var drift: Vector2 = ed[4]
		var pupil_c := ec + drift * r + Vector2(sin(t * 9.0 + float(ed[3])) * 1.6, cos(t * 12.7 + float(ed[3])) * 1.4)
		var pupil_r := erad * 0.52
		var pupil_col := GamePalette.COLOR_PLAYER_PUPIL
		pupil_col.a = alpha
		player.draw_circle(pupil_c, pupil_r, pupil_col)
		var hl_col := Color.WHITE
		hl_col.a = alpha
		player.draw_circle(pupil_c + Vector2(-pupil_r * 0.3, -pupil_r * 0.35), pupil_r * 0.28, hl_col)

	# Beak agape (front view), opening wider as the animation plays.
	var agape := t * 2.5
	var beak := PackedVector2Array([
		Vector2(-r * 0.30, r * 0.06 - agape * 0.4 + rise),
		Vector2(r * 0.30, r * 0.06 - agape * 0.4 + rise),
		Vector2(0, r * 0.36 + agape + rise),
	])
	player.draw_colored_polygon(beak, beak_col)
	player.draw_polyline(PackedVector2Array([beak[0], beak[2], beak[1]]), outline_col, 1.8, true)
