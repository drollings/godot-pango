class_name Block
extends Node2D

## Pushable / slidable block entity. Logical grid position is managed by GridBoard;
## `pos` (in cell units) and `frac` provide continuous slide kinematics while
## `cell` is the current anchor tile center.

enum BlockState { STATIONARY, SLIDING, SHATTERED, PUSHING }
## Numeric values match GridBoard.TileType (BLOCK = 2, DIAMOND_BLOCK = 3).
enum Kind { BLOCK = 2, DIAMOND = 3 }

var legacy_board_node: Node = null

var board: Node:
	get:
		return legacy_board_node if legacy_board_node != null else (context.common.host_node() if context != null and context.common != null else null)
	set(value):
		legacy_board_node = value
		context = BoardEntityContext.coerce(value) if value != null else null
var context: BoardEntityContext = null
var kind: int = Kind.BLOCK
var spec: BlockSpec = null
var state: int = BlockState.STATIONARY

var cell: Vector2i = Vector2i.ZERO
var pos: Vector2 = Vector2.ZERO
var slide_dir: Vector2i = Vector2i.ZERO
var push_dir: Vector2i = Vector2i.ZERO  ## Direction of active slow push (PUSHING state)
var slide_speed: float = GameTuning.SLIDE_SPEED_CELLS
var frac: float = 0.0

var crush_chain: int = 0
## Normalized damage taken: 0.0 undamaged, >= 1.0 destroyed. Raw incoming damage is
## divided by max_damage (block durability), so durability 2 blocks tolerate 2.0 raw.
const CRACK_CATEGORY_SIZE := 0.2  ## Each 0.2 damage band is one crack drawing category (levels 1-5).
var damage: float = 0.0  ## Normalized damage fraction (0.0-1.0 destroyed).
var durability: float = 1.0  ## Raw damage tolerated before destruction.

var max_damage: float:
	get:
		return durability
	set(value):
		durability = value
var crack_level: int = 0

var is_hatch_spawn: bool = false
var hatch_locked: bool = false
var hatch_progress: float = 0.0
var dig_flash: float = 0.0

var recoil_timer: float = 0.0
var recoil_dir: Vector2 = Vector2.ZERO
var destroyed: bool = false
var anim_clock: float = 0.0

const CRACK_SEGMENTS: Array = [
	[Vector2(-0.7, -0.6), Vector2(-0.25, -0.18), Vector2(-0.42, 0.12), Vector2(0.05, 0.42), Vector2(-0.08, 0.72)],
	[Vector2(-0.25, -0.18), Vector2(0.18, -0.35), Vector2(0.45, -0.12), Vector2(0.74, -0.22)],
	[Vector2(0.05, 0.42), Vector2(0.42, 0.3), Vector2(0.66, 0.58)],
	[Vector2(-0.42, 0.12), Vector2(-0.72, 0.28)],
	[Vector2(0.05, 0.42), Vector2(0.3, 0.55), Vector2(0.62, 0.48)],
	[Vector2(-0.42, 0.12), Vector2(-0.55, -0.15), Vector2(-0.78, -0.05)],
]
var _spec_slow_pushable: bool = true
var _spec_kickable: bool = true
var _spec_standard_impact: bool = true
var _spec_diamond_impact: bool = false
var _spec_diamond_rule_member: bool = false
var _spec_crackable: bool = true
var _spec_enemy_diggable: bool = true
var _spec_enemy_chewable: bool = true
var _spec_hatch_capable: bool = true
var _spec_counts_shatter: bool = true
var _spec_scales_durability: bool = true
var _spec_legacy_tile_type: int = 2


func setup(p_board, cell_pos: Vector2i, p_kind: int, durability_value: int, hatch_spawn: bool) -> void:
	setup_context(BoardEntityContext.coerce(p_board), cell_pos, p_kind, durability_value, hatch_spawn)


func setup_context(p_context: BoardEntityContext, cell_pos: Vector2i, p_kind: int, durability_value: int, hatch_spawn: bool) -> void:
	context = p_context
	legacy_board_node = p_context.legacy_board() if p_context != null else null
	cell = cell_pos
	pos = Vector2(cell_pos)
	kind = p_kind
	state = BlockState.STATIONARY
	slide_dir = Vector2i.ZERO
	push_dir = Vector2i.ZERO
	slide_speed = GameTuning.SLIDE_SPEED_CELLS
	frac = 0.0
	crush_chain = 0
	var catalog: BlockCatalog = BlockCatalog.for_config(context.state.config if context != null and context.state != null else null)
	spec = catalog.spec_for_kind(p_kind)
	if spec == null:
		push_error("Block.setup_context: unknown kind %d, falling back to BLOCK spec" % p_kind)
		spec = catalog.spec_for_kind(Kind.BLOCK)
	_cache_spec_capabilities(p_kind)
	self.durability = GameTuning.block_durability_value(durability_value, _spec_scales_durability)
	damage = 0.0
	crack_level = 0
	is_hatch_spawn = hatch_spawn
	hatch_locked = false
	hatch_progress = 0.0
	dig_flash = 0.0
	recoil_timer = 0.0
	recoil_dir = Vector2.ZERO
	destroyed = false
	anim_clock = 0.0


func _cache_spec_capabilities(p_kind: int) -> void:
	if spec != null:
		_spec_slow_pushable = spec.slow_pushable
		_spec_kickable = spec.kickable
		_spec_standard_impact = spec.impact_class == BlockSpec.ImpactClass.STANDARD
		_spec_diamond_impact = spec.impact_class == BlockSpec.ImpactClass.DIAMOND
		_spec_diamond_rule_member = spec.diamond_rule_member
		_spec_crackable = spec.crackable
		_spec_enemy_diggable = spec.enemy_diggable
		_spec_enemy_chewable = spec.enemy_chewable
		_spec_hatch_capable = spec.hatch_capable
		_spec_counts_shatter = spec.counts_shatter_stat
		_spec_scales_durability = spec.scales_durability
		_spec_legacy_tile_type = spec.legacy_tile_type
		return
	_spec_slow_pushable = p_kind == Kind.BLOCK
	_spec_kickable = p_kind == Kind.BLOCK or p_kind == Kind.DIAMOND
	_spec_standard_impact = p_kind == Kind.BLOCK
	_spec_diamond_impact = p_kind == Kind.DIAMOND
	_spec_diamond_rule_member = p_kind == Kind.DIAMOND
	_spec_crackable = p_kind == Kind.BLOCK
	_spec_enemy_diggable = false
	_spec_enemy_chewable = false
	_spec_hatch_capable = p_kind == Kind.BLOCK
	_spec_counts_shatter = p_kind == Kind.BLOCK
	_spec_scales_durability = p_kind == Kind.BLOCK
	_spec_legacy_tile_type = 3 if p_kind == Kind.DIAMOND else 2


func spec_slow_pushable() -> bool:
	return _spec_slow_pushable


func spec_kickable() -> bool:
	return _spec_kickable


func spec_standard_impact() -> bool:
	return _spec_standard_impact


func spec_diamond_impact() -> bool:
	return _spec_diamond_impact


func spec_diamond_rule_member() -> bool:
	return _spec_diamond_rule_member


func spec_crackable() -> bool:
	return _spec_crackable


func spec_enemy_diggable() -> bool:
	return _spec_enemy_diggable


func spec_enemy_chewable() -> bool:
	return _spec_enemy_chewable


func spec_hatch_capable() -> bool:
	return _spec_hatch_capable


func spec_counts_shatter() -> bool:
	return _spec_counts_shatter


func spec_legacy_tile_type() -> int:
	return _spec_legacy_tile_type


func mark_visual_active() -> void:
	if context != null and context.state != null:
		context.state.mark_visual_active(self)


func mark_visual_dirty() -> void:
	if context != null and context.common != null:
		context.common.request_visual_dirty(self)
	else:
		queue_redraw()


func pulse_dig_flash(value: float) -> void:
	if value > dig_flash:
		dig_flash = value
		mark_visual_active()
		mark_visual_dirty()


func needs_visual_tick() -> bool:
	return not destroyed and (recoil_timer > 0.0 or dig_flash > 0.0 or hatch_locked)


func start_slide(dir: Vector2i, speed: float) -> void:
	state = BlockState.SLIDING
	slide_dir = dir
	slide_speed = speed
	frac = 0.0
	pos = Vector2(cell)
	crush_chain = 0
	recoil_timer = 0.0
	hatch_locked = false
	mark_visual_dirty()


func apply_crack_damage(amount: float = CRACK_CATEGORY_SIZE) -> bool:
	## Deals raw normalized damage (0.7 = 70% of a durability-1 block); returns true
	## if this destroys the block (damage >= 1.0, scaled by durability).
	if state == BlockState.SHATTERED or not spec_crackable():
		return false
	var before := damage
	if amount > 0.0:
		damage += amount / maxf(durability, 0.0001)
	if damage <= 0.0:
		crack_level = 0
	else:
		crack_level = clampi(int(ceil(damage / CRACK_CATEGORY_SIZE - 0.000001)), 1, 5)
	if damage != before:
		mark_visual_dirty()
	return damage >= 1.0


func trigger_recoil(dir: Vector2) -> void:
	recoil_timer = 0.18
	recoil_dir = dir
	mark_visual_active()
	mark_visual_dirty()


func tick_visual(dt: float) -> bool:
	if not needs_visual_tick():
		return false
	anim_clock += dt
	if recoil_timer > 0.0:
		recoil_timer = maxf(0.0, recoil_timer - dt)
	if dig_flash > 0.0:
		dig_flash = maxf(0.0, dig_flash - dt)
	mark_visual_dirty()
	return needs_visual_tick()


func _draw() -> void:
	if destroyed or state == BlockState.SHATTERED or context == null:
		return
	var cell_px: float = float(context.state.cell_size)
	var draw_offset := Vector2.ZERO
	if recoil_timer > 0.0:
		draw_offset = -recoil_dir * sin(recoil_timer * 55.0) * recoil_timer * 28.0
	elif dig_flash > 0.0:
		draw_offset = (Vector2(sin(anim_clock * 95.0), cos(anim_clock * 83.0)) * 3.2 * clampf(dig_flash * 5.0, 0.2, 1.0))
	elif hatch_locked:
		var shake_amp := 1.5 + hatch_progress * 4.5
		draw_offset = Vector2(sin(anim_clock * 72.0), cos(anim_clock * 61.0)) * shake_amp

	var base_pos := draw_offset
	if state == BlockState.SLIDING and slide_dir != Vector2i.ZERO:
		_draw_slide_streaks(cell_px)

	# Block body via SVG texture.
	var sprite_name: String = spec.sprite_name if spec != null and not spec.sprite_name.is_empty() else ("diamond_block" if kind == Kind.DIAMOND else "block")
	var box_px := cell_px * 0.94
	var squash := Vector2.ONE
	if state == BlockState.SLIDING:
		if slide_dir.x != 0:
			squash = Vector2(1.05, 0.93)
		else:
			squash = Vector2(0.93, 1.05)
	GameDrawing.draw_svg_centered(self, sprite_name, base_pos, Vector2(box_px, box_px) * squash)

	# Hatch spawn markings: pulsing amber halo ring around center + amber corner brackets.
	if is_hatch_spawn and spec_hatch_capable() and state == BlockState.STATIONARY:
		var pulse := 0.55 + 0.45 * sin(anim_clock * (5.0 if not hatch_locked else 16.0))
		var hc := GamePalette.COLOR_HATCH_AMBER
		hc.a = 0.42 + 0.45 * pulse
		if hatch_locked:
			hc = GamePalette.COLOR_HATCH_LOCKED
			hc.a = 0.55 + 0.4 * pulse
		draw_arc(base_pos, box_px * 0.25, 0.0, TAU, 28, GamePalette.COLOR_HATCH_RING_SHADOW, 4.0, true)
		draw_arc(base_pos, box_px * 0.25, 0.0, TAU, 28, hc, 2.4, true)
		var half := box_px * 0.36
		var arm := 7.0
		for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			var c: Vector2 = base_pos + Vector2(corner.x * half, corner.y * half)
			draw_line(c, c + Vector2(-corner.x * arm, 0), hc, 2.6, true)
			draw_line(c, c + Vector2(0, -corner.y * arm), hc, 2.6, true)

	# Dig alert tint (an enemy is chewing through this block).
	if dig_flash > 0.0:
		var dc := GamePalette.COLOR_DIG_ALERT
		dc.a = 0.25 + 0.25 * sin(anim_clock * 40.0)
		draw_rect(Rect2(base_pos - Vector2(box_px, box_px) * 0.46, Vector2(box_px, box_px) * 0.92), dc, false, 3.0)

	# Crack states (damage or hatch telegraph).
	var effective_cracks := crack_level
	if hatch_locked:
		effective_cracks = maxi(effective_cracks, 1 if hatch_progress < 0.5 else (2 if hatch_progress < 0.8 else 3))
	if dig_flash > 0.0:
		effective_cracks = maxi(effective_cracks, 2)

	if effective_cracks > 0:
		var half_ext := box_px * 0.43
		var line_w := 2.2
		for i in range(mini(effective_cracks + 1, CRACK_SEGMENTS.size())):
			var seg: Array = CRACK_SEGMENTS[i]
			var pts := PackedVector2Array()
			for pt in seg:
				pts.append(base_pos + (pt as Vector2) * half_ext)
			draw_polyline(pts, GamePalette.COLOR_CRACK_OUTLINE, line_w + 1.8, true)
			draw_polyline(pts, GamePalette.COLOR_BLOCK_CREAM, line_w, true)


func _draw_slide_streaks(cell_px: float) -> void:
	var d := Vector2(slide_dir)
	var perp := Vector2(-d.y, d.x)
	for i in range(3):
		var side := (float(i) - 1.0) * cell_px * 0.24
		var start := -d * cell_px * 0.52 + perp * side
		var end := -d * cell_px * (0.95 + 0.12 * float(i)) + perp * side
		var streak := GamePalette.COLOR_SLIDE_STREAK
		streak.a = 0.6 - float(i) * 0.14
		draw_line(start, end, streak, 3.0, true)
