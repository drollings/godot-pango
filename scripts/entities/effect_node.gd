class_name EffectNode
extends Node2D

## Self-contained deterministic vector effect node (shards, ring, sparkle, text).
## Driven by EffectManager.tick_effects() — no scene-tree timers required.

var kind: StringName = &"shards"
var age: float = 0.0
var lifetime: float = 0.5
var base_color: Color = Color.WHITE
var accent_color: Color = Color.WHITE
var text: String = ""
var font_size: int = 20
var max_radius: float = 40.0
var line_width: float = 3.0

const USE_MULTIMESH_SHARDS: bool = false

var _particles: Array[EffectParticle] = []


func setup_shards(pos: Vector2, count: int, col: Color, accent: Color, speed_min: float, speed_max: float, duration: float, rng: RandomNumberGenerator, shard_scale: float = 1.0) -> void:
	kind = &"shards"
	position = pos
	base_color = col
	accent_color = accent
	lifetime = duration
	age = 0.0
	_particles.clear()
	for i in range(count):
		var ang := (TAU * float(i) / float(maxi(1, count))) + rng.randf_range(-0.28, 0.28)
		var spd := rng.randf_range(speed_min, speed_max)
		var particle := EffectParticle.new()
		particle.p = Vector2.ZERO
		particle.v = Vector2(cos(ang), sin(ang)) * spd
		particle.rot = rng.randf_range(0.0, TAU)
		particle.spin = rng.randf_range(-11.0, 11.0)
		particle.size = rng.randf_range(3.0, 7.0) * shard_scale
		particle.alt = (i % 3 == 0)
		_particles.append(particle)
	queue_redraw()


func setup_ring(pos: Vector2, radius: float, col: Color, duration: float, width: float = 4.0) -> void:
	kind = &"ring"
	position = pos
	max_radius = radius
	base_color = col
	lifetime = duration
	line_width = width
	age = 0.0
	queue_redraw()


func setup_sparkles(pos: Vector2, count: int, col: Color, radius: float, duration: float, rng: RandomNumberGenerator) -> void:
	kind = &"sparkle"
	position = pos
	base_color = col
	lifetime = duration
	max_radius = radius
	age = 0.0
	_particles.clear()
	for i in range(count):
		var ang := rng.randf_range(0.0, TAU)
		var dist := rng.randf_range(radius * 0.15, radius)
		var sparkle := EffectParticle.new()
		sparkle.p = Vector2(cos(ang), sin(ang)) * dist
		sparkle.size = rng.randf_range(4.0, 9.0)
		sparkle.phase = rng.randf_range(0.0, TAU)
		_particles.append(sparkle)
	queue_redraw()


func setup_text(pos: Vector2, content: String, col: Color, duration: float = 0.95, size: int = 21) -> void:
	kind = &"text"
	position = pos
	text = content
	base_color = col
	lifetime = duration
	font_size = size
	age = 0.0
	queue_redraw()


func tick(dt: float) -> bool:
	age += dt
	if age >= lifetime:
		return false
	match kind:
		&"shards":
			for p in _particles:
				p.p = p.p + p.v * dt
				p.v = p.v * exp(-5.2 * dt)
				p.rot = p.rot + p.spin * dt
	queue_redraw()
	return true


func _draw() -> void:
	var t := clampf(age / maxf(lifetime, 0.001), 0.0, 1.0)
	var alpha := 1.0 - t
	match kind:
		&"shards":
			for p in _particles:
				var center: Vector2 = p.p
				var s: float = p.size * (1.0 - 0.45 * t)
				var r: float = p.rot
				var pts := PackedVector2Array(
					[
						center + Vector2(-s, -s * 0.6).rotated(r),
						center + Vector2(s, -s * 0.6).rotated(r),
						center + Vector2(s, s * 0.6).rotated(r),
						center + Vector2(-s, s * 0.6).rotated(r),
					]
				)
				var col := accent_color if p.alt else base_color
				col.a *= alpha
				if s > 0.3:
					draw_colored_polygon(pts, col)
		&"ring":
			var ease_out := 1.0 - pow(1.0 - t, 3.0)
			var radius := lerpf(4.0, max_radius, ease_out)
			var c := base_color
			c.a *= alpha
			draw_arc(Vector2.ZERO, radius, 0.0, TAU, 48, c, maxf(1.0, line_width * alpha), true)
		&"sparkle":
			for p in _particles:
				var sp: Vector2 = p.p
				var sz: float = p.size * sin(t * PI)
				var phase: float = p.phase
				var pts := GameDrawing.star_points(sp, sz, sz * 0.28 * sqrt(2.0), 4, phase - PI * 0.5)
				var c := base_color
				c.a *= alpha
				if sz > 0.3:
					draw_colored_polygon(pts, c)
		&"text":
			var font := GameDrawing.hud_font()
			var y_off := -38.0 * (1.0 - pow(1.0 - t, 2.0))
			var c := base_color
			c.a *= clampf(alpha * 1.6, 0.0, 1.0)
			var oc := GamePalette.COLOR_EFFECT_TEXT_OUTLINE
			oc.a *= c.a
			var pos := Vector2(0, y_off)
			draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, -1.0, font_size, 5, oc)
			draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, -1.0, font_size, c)
