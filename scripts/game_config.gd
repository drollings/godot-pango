class_name GameConfig
extends RefCounted

## Centralized tuning constants, geometry, palette, and tree-independent
## singleton/SVG accessors for Pango.
##
## Autoload singletons are resolved via the SceneTree root (Variant) rather than
## bare global identifiers so every script also compiles and runs under
## `godot --headless --script res://tools/verify_*.gd` (Godot's --script mode does
## not register autoload names in the GDScript global namespace).

# ---------------------------------------------------------------------------
# Arena & viewport geometry
# ---------------------------------------------------------------------------

const DESIGN_SIZE := Vector2(1280.0, 960.0)
const DEFAULT_GRID_WIDTH := 15   ## Includes 1-tile WALL border -> 13x15 playable cells.
const DEFAULT_GRID_HEIGHT := 17  ## Includes 1-tile WALL border -> 13x15 playable cells.
const CELL_SIZE := 48.0
const BOARD_ORIGIN := Vector2(280.0, 80.0)  ## Top-left pixel of cell (0, 0) on canvas.

const FIXED_DT := 1.0 / 120.0
const MAX_SUBSTEPS := 20

# ---------------------------------------------------------------------------
# Directions (clockwise starting UP — stable order for deterministic AI)
# ---------------------------------------------------------------------------

const DIRS: Array[Vector2i] = [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]

# ---------------------------------------------------------------------------
# Player tuning defaults (LevelConfig can override per round)
# ---------------------------------------------------------------------------

const STARTING_LIVES := 3

## Volume policy: single source for volume defaults and stepping behavior.
## (Legacy config-load defaults of 0.35 for music are intentionally preserved
## in GameManager.load_game; these constants govern fresh-install defaults.)
const DEFAULT_SFX_VOLUME := 0.8
const DEFAULT_MUSIC_VOLUME := 0.4
const VOLUME_STEPS: Array[float] = [0.0, 0.2, 0.4, 0.6, 0.8, 1.0]

## Next step in the cyclic volume ladder from the nearest step to `cur`.
static func next_volume_step(cur: float) -> float:
	var best_i := 0
	var best_d := 999.0
	for i in range(VOLUME_STEPS.size()):
		var d := absf(VOLUME_STEPS[i] - cur)
		if d < best_d:
			best_d = d
			best_i = i
	return VOLUME_STEPS[(best_i + 1) % VOLUME_STEPS.size()]

## Pause-menu style toggle: wrap to silence above the default, else +0.2.
static func toggle_volume(cur: float) -> float:
	return 0.0 if cur > DEFAULT_SFX_VOLUME else cur + 0.2
const MAX_LIVES_CAP := 8  ## Max lives (HUD shows up to 2 rows x 4 icons).
const MAX_QUOTA_BEES := 16  ## Max bees in a level quota (HUD shows up to 16 bee icons).
const PLAYER_SPEED_CELLS := 7.6
const SHOVE_COOLDOWN := 0.13
const PUSH_ANIM_DURATION := 0.20
const PECK_ANIM_DURATION := 0.26
const PUSH_SPEED_CELLS := 4.2  ## Base slow-push speed in cells/s (before round speed pacing).
const INPUT_BUFFER_TIME := 0.22
const CORNER_SNAP_CELLS := 0.30
const SPAWN_INVULN_DURATION := 2.6
const DEATH_BOUNCE_DURATION := 0.25  ## Quarter-second up-and-down bounce before the death fade-out begins.
const DEATH_FADE_DURATION := 0.75  ## Post-bounce phase duration (sinking/settle; opacity holds until the tail below).
const DEATH_FADE_TAIL_DURATION := 0.2  ## Only the final 0.2s of the death animation actually fades out.
const RESPAWN_DELAY := DEATH_BOUNCE_DURATION + DEATH_FADE_DURATION  ## Bounce + fade; respawn when the animation completes.
const RESPAWN_STUN_RADIUS := 4.0
const RESPAWN_STUN_DURATION := 2.2
const PLAYER_HIT_RADIUS := 0.66  ## In cell units (center-to-center contact threshold).
const STUNNED_SQUISH_RADIUS := 0.62  ## Player touching a STUNNED bee within this distance squishes it.

# ---------------------------------------------------------------------------
# Global speed pacing (round 1 = 60% of base speed, +2% of base speed per round)
# ---------------------------------------------------------------------------

const INITIAL_SPEED_FACTOR := 0.60
const SPEED_FACTOR_PER_ROUND := 0.02

static func round_speed_scale(round_num: int) -> float:
	return INITIAL_SPEED_FACTOR + SPEED_FACTOR_PER_ROUND * float(maxi(1, round_num) - 1)

## Normalized blocked-peck damage: 0.70 in round 1, -0.02 per round, floored at BLOCKED_PECK_DAMAGE_MIN.
static func blocked_peck_damage_for_round(round_num: int) -> float:
	return maxf(BLOCKED_PECK_DAMAGE_MIN, BLOCKED_PECK_DAMAGE_BASE - BLOCKED_PECK_DAMAGE_PER_ROUND * float(maxi(1, round_num) - 1))

## Normalized chew damage per bite: 0.25 in round 1, +0.05 per round.
static func chew_damage_for_round(round_num: int) -> float:
	return minf(CHEW_DAMAGE_MAX, CHEW_DAMAGE_BASE + CHEW_DAMAGE_PER_ROUND * float(maxi(1, round_num) - 1))

# ---------------------------------------------------------------------------
# Block & slide defaults
# ---------------------------------------------------------------------------

const SLIDE_SPEED_CELLS := 22.0
const SLIDE_HIT_RADIUS := 0.80  ## Point-to-segment sweep radius in cell units.
const CRUSH_STOPS_BLOCK_DEFAULT := false

# ---------------------------------------------------------------------------
# Enemy AI defaults
# ---------------------------------------------------------------------------

const ENEMY_BASE_SPEED_CELLS := 3.3
const ENEMY_SPEED_PER_ROUND := 0.18
const ENEMY_MAX_SPEED_CELLS := 6.5
const ENEMY_CHASE_SPEED_MULT := 1.12
const SPAWN_TELEGRAPH_DURATION := 1.25
const STUN_DURATION := 2.6
const STUN_COOLDOWN := 4.0  ## Post-stun immunity so enemies cannot be perma-stunlocked.
const CHASE_DURATION := 4.0
const PATROL_DURATION_MIN := 2.2
const PATROL_DURATION_MAX := 4.6
const PATROL_STRAIGHT_BIAS := 0.68
const CHASE_TURN_BIAS := 0.80
const AGGRO_RANGE_CELLS := 5.5
const ENEMY_DIG_DELAY := 1.35
const ENEMY_DIG_TELEGRAPH := 0.75
const ENEMY_RELOCATE_TIMEOUT := 10.0
const HATCH_INTERVAL := 3.2
const HATCH_AFTER_CRUSH_DELAY := 0.65
const ROUND_CLEAR_SETTLE_DELAY := 0.45
const ROUND_CLEAR_MAX_WAIT := 1.2

# ---------------------------------------------------------------------------
# Scoring defaults
# ---------------------------------------------------------------------------

const ENEMY_CRUSH_POINTS := 400
const SHATTER_BLOCK_POINTS := 0
const MAX_DIAMOND_BLOCKS_PER_LEVEL := 3  ## Hard cap: never more than 3 diamond blocks in any level.
const DIAMOND_ALIGN_COUNT := 3
const DIAMOND_ALIGN_POINTS := 5000
const DIAMOND_ALIGN_STUN_DURATION := 4.0
const DIAMOND_SHATTER_POINTS := 1000
const ROUND_CLEAR_BASE_BONUS := 1000
const PAR_TIME_SECONDS := 75.0
const TIME_BONUS_PER_SECOND := 50
const EXTRA_LIFE_FIRST_SCORE := 10000
const EXTRA_LIFE_SCORE_STEP := 15000
const AUTO_ADVANCE_TALLY_SECONDS := 0.0  ## >0 auto-advances the tally screen.

# ---------------------------------------------------------------------------
# Game feel / feedback
# ---------------------------------------------------------------------------

const SHAKE_WALL_SHATTER := 4.5
const SHAKE_ENEMY_CRUSH := 3.5
const SHAKE_COMBO_STEP := 2.5
const SHAKE_PLAYER_HIT := 15.0
const SHAKE_DIAMOND := 6.5
const SHAKE_DECAY := 38.0
const SHAKE_MAX_OFFSET := 18.0
const HIT_STOP_PER_EXTRA_KILL := 0.045
const HIT_STOP_MAX := 0.13
const WALL_SHAKE_DURATION := 0.85  ## Seconds the wall wave-shake animation plays after a wall peck.
const BLOCKED_PECK_DAMAGE_BASE := 0.70  ## Normalized damage (0.0-1.0 scale) a blocked-from-flying player peck deals in round 1.
const BLOCKED_PECK_DAMAGE_PER_ROUND := 0.02  ## Player blocked-peck damage lost per round after round 1.
const BLOCKED_PECK_DAMAGE_MIN := 0.20  ## Floor for player blocked-peck damage, keeping late-round break times bounded.
const CHEW_DAMAGE_BASE := 0.25  ## Normalized damage an angry bee deals per chew bite in round 1.
const CHEW_DAMAGE_PER_ROUND := 0.05  ## Bee chew damage gained per round after round 1.
const CHEW_DAMAGE_MAX := 1.0  ## Cap on bee chew damage so late rounds cannot one-shot durable blocks.
const ENEMY_DIG_DAMAGE := 1.0  ## Raw normalized damage dealt by one completed calm-bee dig cycle (durability 1 breaks in one dig, durability 2 in two).
const SLIDE_IMPACT_GRAZE_DAMAGE := 0.30  ## Normalized damage a sliding-block impact deals when crack_blocks_on_impact is on.
const CHEW_COOLDOWN := 0.8  ## Seconds between angry-bee chew bites.
const CHEW_SHORTCUT_MIN_SAVING_CELLS := 4  ## Min BFS cells chewing through a front block must save vs the best open route to the player.
const SQUISH_ANGER_CHANCE := 0.20  ## Chance a squish angers a remaining bee.
const ANGER_NO_PATH_DELAY := 2.0  ## Seconds without a BFS path to the player before a bee angers.
const TIME_ANGER_CHANCE_PER_SECOND := 0.01  ## Flat per-bee chance to anger per second of non-paused level time.
const WALL_KICK_QUOTA_RISK_CHANCE := 0.10  ## Chance a wall kick adds bonus bees to the quota.
const WALL_KICK_BONUS_BEES := 1  ## Bees added to quota/pending when the wall-kick risk hits.
const BEE_MAX_MADNESS := 5  ## Hive madness cap; at max, angry bees turn to face the player and always chew through blocks toward them.

# ---------------------------------------------------------------------------
# Warm Pango clone palette (Pango.jpg: coral-red blocks + cream-yellow '+' & bottom
# bevel, mint-green pinstripe border, green Pango, pale-yellow bees, black floor)
# ---------------------------------------------------------------------------

const COLOR_BG := Color("070503")
const COLOR_FLOOR := Color("0a0704")
const COLOR_GRID_LINE := Color(0.38, 0.26, 0.12, 0.22)
const COLOR_GRID_DOT := Color(0.65, 0.45, 0.18, 0.28)
const COLOR_BORDER_GREEN := Color("7bf282")
const COLOR_BORDER_LIGHT := Color("c1ff9a")
const COLOR_BORDER_DARK := Color("3cc45a")
const COLOR_BORDER_EDGE := Color("d4ffb8")

const COLOR_HUD_TEXT := Color("ffe566")
const COLOR_HUD_CREAM := Color("fff3b8")
const COLOR_HUD_ACCENT := Color("9dff9d")
const COLOR_HUD_GREEN := Color("6dff8e")
const COLOR_HUD_DIM := Color("c2a882")
const COLOR_HUD_RED := Color("ff5b5c")
const COLOR_HUD_GOLD := Color("ffe066")

const COLOR_PANEL_BG := Color(0.045, 0.03, 0.018, 0.95)
const COLOR_PANEL_EDGE := Color(0.45, 0.92, 0.5, 0.6)
const COLOR_PANEL_EDGE_GOLD := Color(1.0, 0.86, 0.35, 0.7)

const COLOR_BLOCK_RED := Color("fb585b")
const COLOR_BLOCK_CREAM := Color("fff09d")
const COLOR_BLOCK_SHARD := Color("fb585b")
const COLOR_GOLD_SHARD := Color("ffe98a")

const COLOR_PANGO_GREEN := Color("58f88e")
const COLOR_PANGO_DARK := Color("28c565")
const COLOR_PANGO_LIGHT := Color("b6ffc7")
const COLOR_PANGO_BELLY := Color("fff09d")
const COLOR_PANGO_BEAK := Color("ffe07a")
const COLOR_PANGO_OUTLINE := Color("0d4526")
const COLOR_OUTLINE := Color("4d2c0c")

const BEE_COLOR := Color("ffeb8a")
const BEE_SHADE := Color("ecc24b")
const ENEMY_COLORS: Array[Color] = [
	Color("ffeb8a"),  # Pale warm cream-yellow (Pango.jpg bees)
	Color("ffd45c"),  # Warm honey yellow
	Color("ffcb45"),  # Golden amber-yellow
	Color("fff0a0"),  # Soft butter yellow
]
const ENEMY_CHASE_COLOR := Color("ffb738")
const ENEMY_STUN_COLOR := Color("fff7d8")

# ---------------------------------------------------------------------------
# Tree-independent singleton accessors (safe in --script tests AND game runs)
# ---------------------------------------------------------------------------

static func root_node(singleton_name: String) -> Variant:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null(NodePath(singleton_name))
	return null

static func gm() -> Variant:
	return root_node("GameManager")

static func sound() -> Variant:
	return root_node("SoundManager")

static func fx() -> Variant:
	return root_node("EffectManager")

static func svg() -> Variant:
	return root_node("SvgManager")

static func gfx() -> Variant:
	return root_node("GraphicsSettings")

static func play_sfx(event: int, overrides: Dictionary = {}) -> void:
	var sm = sound()
	if sm != null:
		sm.call("play_sfx", event, overrides)

static func play_sfx_named(event_name: String, overrides: Dictionary = {}) -> void:
	sfx_name_play(event_name, overrides)

static func _fallback_sfx_id(event_name: String) -> int:
	# Ordinals come from the shared catalog (mirror of SoundManager.SoundEvent).
	return SfxCatalog.ordinal_of(event_name)

static var _sfx_id_cache: Dictionary = {}  ## event_name -> resolved SoundEvent ordinal (resolved once).

static func sfx_id(event_name: String) -> int:
	if _sfx_id_cache.has(event_name):
		return int(_sfx_id_cache[event_name])
	# Resolve from SoundManager's SoundEvent dictionary when available.
	# SoundEvent is a script constant enum accessible via get_script_constant_map().
	var resolved := _fallback_sfx_id(event_name)
	var sm = sound()
	if sm != null:
		var script: Script = sm.get_script() as Script
		if script != null:
			var cmap: Dictionary = script.get_script_constant_map()
			if cmap.has("SoundEvent"):
				var emap: Dictionary = cmap["SoundEvent"]
				if emap.has(event_name):
					resolved = int(emap[event_name])
	_sfx_id_cache[event_name] = resolved
	return resolved

static func sfx_name_play(event_name: String, overrides: Dictionary = {}) -> void:
	var sm = sound()
	if sm != null:
		sm.call("play_sfx", sfx_id(event_name), overrides)

static func request_shake(intensity: float) -> void:
	var gm_node = gm()
	if gm_node != null:
		gm_node.call("request_screen_shake", intensity)

static func play_music(track: String, fade: float = 0.25) -> void:
	var sm = sound()
	if sm != null:
		var path := "res://assets/music/%s.wav" % track if not track.begins_with("res://") else track
		sm.call("play_music", path, fade)

# ---------------------------------------------------------------------------
# SVG texture access (delegates to SvgManager when present, static cache fallback)
# ---------------------------------------------------------------------------

static var _local_svg_cache: Dictionary = {}
static var _hud_font: Font = null

static func hud_font() -> Font:
	if _hud_font != null:
		return _hud_font
	if ResourceLoader.exists("res://assets/fonts/SourceCodePro-Bold.otf"):
		_hud_font = ResourceLoader.load("res://assets/fonts/SourceCodePro-Bold.otf") as Font
	if _hud_font == null:
		_hud_font = ThemeDB.fallback_font
	return _hud_font

static func svg_texture(sprite_name: String) -> Texture2D:
	var sm = svg()
	if sm != null:
		var t: Variant = sm.call("get_sprite", sprite_name)
		if t is Texture2D:
			return t as Texture2D
	if _local_svg_cache.has(sprite_name):
		return _local_svg_cache[sprite_name] as Texture2D
	var path := "res://assets/svg/%s.svg" % sprite_name
	if ResourceLoader.exists(path):
		var tex := ResourceLoader.load(path) as Texture2D
		if tex != null:
			_local_svg_cache[sprite_name] = tex
			return tex
	return null

static func draw_svg_centered(canvas: CanvasItem, sprite_name: String, center: Vector2, size: Vector2, modulate: Color = Color.WHITE) -> void:
	var tex := svg_texture(sprite_name)
	if tex == null:
		return
	var rect := Rect2(center - size * 0.5, size)
	canvas.draw_texture_rect(tex, rect, false, modulate)

# ---------------------------------------------------------------------------
# Vector drawing helpers (crisp ellipses, polygons, rounded cards)
# ---------------------------------------------------------------------------

static var _unit_circle_cache: Dictionary = {}

static func unit_circle(segments: int = 24) -> PackedVector2Array:
	if _unit_circle_cache.has(segments):
		return _unit_circle_cache[segments] as PackedVector2Array
	var pts := PackedVector2Array()
	for i in range(segments):
		var a := TAU * float(i) / float(segments)
		pts.append(Vector2(cos(a), sin(a)))
	_unit_circle_cache[segments] = pts
	return pts

static var _ellipse_scratch: PackedVector2Array = []  ## Reused point buffer (caller draws immediately).
static var _ellipse_scratch_outer: PackedVector2Array = []  ## Reused outline buffer.

static func draw_ellipse(canvas: CanvasItem, center: Vector2, radii: Vector2, color: Color, outline: Color = Color.TRANSPARENT, outline_w: float = 0.0, rot: float = 0.0, segments: int = 24) -> void:
	var unit := unit_circle(segments)
	var pts := _ellipse_scratch
	pts.resize(segments + 1)
	var rot_x := Vector2(cos(rot), sin(rot))
	var rot_y := Vector2(-sin(rot), cos(rot))
	for i in range(segments):
		var u: Vector2 = unit[i]
		pts[i] = center + rot_x * (u.x * radii.x) + rot_y * (u.y * radii.y)
	pts[segments] = pts[0]
	if outline.a > 0.0 and outline_w > 0.0:
		var fill_outer := _ellipse_scratch_outer
		fill_outer.resize(segments)
		for i in range(segments):
			var u: Vector2 = unit[i]
			fill_outer[i] = center + rot_x * (u.x * (radii.x + outline_w * 0.5)) + rot_y * (u.y * (radii.y + outline_w * 0.5))
		canvas.draw_colored_polygon(fill_outer, outline)
	canvas.draw_colored_polygon(pts, color)

static func make_card_style(bg: Color = COLOR_PANEL_BG, border: Color = COLOR_PANEL_EDGE, radius: int = 10, border_w: int = 2) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	sb.anti_aliasing = true
	return sb
