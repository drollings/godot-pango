class_name GameConfig
extends RefCounted

## Compatibility façade for tuning, palette, drawing, and temporary
## service entry points. Domain code should depend on the concrete owners.

# Canonical tuning/geometry/scoring constants live in GameTuning.
const DESIGN_SIZE := GameTuning.DESIGN_SIZE
const DEFAULT_GRID_WIDTH := GameTuning.DEFAULT_GRID_WIDTH
const DEFAULT_GRID_HEIGHT := GameTuning.DEFAULT_GRID_HEIGHT
const CELL_SIZE := GameTuning.CELL_SIZE
const BOARD_ORIGIN := GameTuning.BOARD_ORIGIN
const FIXED_DT := GameTuning.FIXED_DT
const MAX_SUBSTEPS := GameTuning.MAX_SUBSTEPS
const DIRS := GameTuning.DIRS
const STARTING_LIVES := GameTuning.STARTING_LIVES
const DEFAULT_SFX_VOLUME := GameTuning.DEFAULT_SFX_VOLUME
const DEFAULT_MUSIC_VOLUME := GameTuning.DEFAULT_MUSIC_VOLUME
const VOLUME_STEPS := GameTuning.VOLUME_STEPS
const MAX_LIVES_CAP := GameTuning.MAX_LIVES_CAP
const MAX_QUOTA_BEES := GameTuning.MAX_QUOTA_BEES
const PLAYER_SPEED_CELLS := GameTuning.PLAYER_SPEED_CELLS
const SHOVE_COOLDOWN := GameTuning.SHOVE_COOLDOWN
const PUSH_ANIM_DURATION := GameTuning.PUSH_ANIM_DURATION
const PECK_ANIM_DURATION := GameTuning.PECK_ANIM_DURATION
const PUSH_SPEED_CELLS := GameTuning.PUSH_SPEED_CELLS
const INPUT_BUFFER_TIME := GameTuning.INPUT_BUFFER_TIME
const CORNER_SNAP_CELLS := GameTuning.CORNER_SNAP_CELLS
const SPAWN_INVULN_DURATION := GameTuning.SPAWN_INVULN_DURATION
const DEATH_BOUNCE_DURATION := GameTuning.DEATH_BOUNCE_DURATION
const DEATH_FADE_DURATION := GameTuning.DEATH_FADE_DURATION
const DEATH_FADE_TAIL_DURATION := GameTuning.DEATH_FADE_TAIL_DURATION
const RESPAWN_DELAY := GameTuning.RESPAWN_DELAY
const RESPAWN_STUN_RADIUS := GameTuning.RESPAWN_STUN_RADIUS
const RESPAWN_STUN_DURATION := GameTuning.RESPAWN_STUN_DURATION
const PLAYER_HIT_RADIUS := GameTuning.PLAYER_HIT_RADIUS
const STUNNED_SQUISH_RADIUS := GameTuning.STUNNED_SQUISH_RADIUS
const INITIAL_SPEED_FACTOR := GameTuning.INITIAL_SPEED_FACTOR
const SPEED_FACTOR_PER_ROUND := GameTuning.SPEED_FACTOR_PER_ROUND
const SLIDE_SPEED_CELLS := GameTuning.SLIDE_SPEED_CELLS
const SLIDE_HIT_RADIUS := GameTuning.SLIDE_HIT_RADIUS
const CRUSH_STOPS_BLOCK_DEFAULT := GameTuning.CRUSH_STOPS_BLOCK_DEFAULT
const ENEMY_BASE_SPEED_CELLS := GameTuning.ENEMY_BASE_SPEED_CELLS
const ENEMY_SPEED_PER_ROUND := GameTuning.ENEMY_SPEED_PER_ROUND
const ENEMY_MAX_SPEED_CELLS := GameTuning.ENEMY_MAX_SPEED_CELLS
const ENEMY_CHASE_SPEED_MULT := GameTuning.ENEMY_CHASE_SPEED_MULT
const SPAWN_TELEGRAPH_DURATION := GameTuning.SPAWN_TELEGRAPH_DURATION
const STUN_DURATION := GameTuning.STUN_DURATION
const STUN_COOLDOWN := GameTuning.STUN_COOLDOWN
const CHASE_DURATION := GameTuning.CHASE_DURATION
const PATROL_DURATION_MIN := GameTuning.PATROL_DURATION_MIN
const PATROL_DURATION_MAX := GameTuning.PATROL_DURATION_MAX
const PATROL_STRAIGHT_BIAS := GameTuning.PATROL_STRAIGHT_BIAS
const CHASE_TURN_BIAS := GameTuning.CHASE_TURN_BIAS
const AGGRO_RANGE_CELLS := GameTuning.AGGRO_RANGE_CELLS
const ENEMY_DIG_DELAY := GameTuning.ENEMY_DIG_DELAY
const ENEMY_DIG_TELEGRAPH := GameTuning.ENEMY_DIG_TELEGRAPH
const ENEMY_RELOCATE_TIMEOUT := GameTuning.ENEMY_RELOCATE_TIMEOUT
const HATCH_INTERVAL := GameTuning.HATCH_INTERVAL
const HATCH_AFTER_CRUSH_DELAY := GameTuning.HATCH_AFTER_CRUSH_DELAY
const ROUND_CLEAR_SETTLE_DELAY := GameTuning.ROUND_CLEAR_SETTLE_DELAY
const ROUND_CLEAR_MAX_WAIT := GameTuning.ROUND_CLEAR_MAX_WAIT
const ENEMY_CRUSH_POINTS := GameTuning.ENEMY_CRUSH_POINTS
const SHATTER_BLOCK_POINTS := GameTuning.SHATTER_BLOCK_POINTS
const MAX_DIAMOND_BLOCKS_PER_LEVEL := GameTuning.MAX_DIAMOND_BLOCKS_PER_LEVEL
const DIAMOND_ALIGN_COUNT := GameTuning.DIAMOND_ALIGN_COUNT
const DIAMOND_ALIGN_POINTS := GameTuning.DIAMOND_ALIGN_POINTS
const DIAMOND_ALIGN_STUN_DURATION := GameTuning.DIAMOND_ALIGN_STUN_DURATION
const DIAMOND_SHATTER_POINTS := GameTuning.DIAMOND_SHATTER_POINTS
const ROUND_CLEAR_BASE_BONUS := GameTuning.ROUND_CLEAR_BASE_BONUS
const PAR_TIME_SECONDS := GameTuning.PAR_TIME_SECONDS
const TIME_BONUS_PER_SECOND := GameTuning.TIME_BONUS_PER_SECOND
const EXTRA_LIFE_FIRST_SCORE := GameTuning.EXTRA_LIFE_FIRST_SCORE
const EXTRA_LIFE_SCORE_STEP := GameTuning.EXTRA_LIFE_SCORE_STEP
const AUTO_ADVANCE_TALLY_SECONDS := GameTuning.AUTO_ADVANCE_TALLY_SECONDS
const SHAKE_WALL_SHATTER := GameTuning.SHAKE_WALL_SHATTER
const SHAKE_ENEMY_CRUSH := GameTuning.SHAKE_ENEMY_CRUSH
const SHAKE_COMBO_STEP := GameTuning.SHAKE_COMBO_STEP
const SHAKE_PLAYER_HIT := GameTuning.SHAKE_PLAYER_HIT
const SHAKE_DIAMOND := GameTuning.SHAKE_DIAMOND
const SHAKE_DECAY := GameTuning.SHAKE_DECAY
const SHAKE_MAX_OFFSET := GameTuning.SHAKE_MAX_OFFSET
const HIT_STOP_PER_EXTRA_KILL := GameTuning.HIT_STOP_PER_EXTRA_KILL
const HIT_STOP_MAX := GameTuning.HIT_STOP_MAX
const WALL_SHAKE_DURATION := GameTuning.WALL_SHAKE_DURATION
const BLOCKED_PECK_DAMAGE_BASE := GameTuning.BLOCKED_PECK_DAMAGE_BASE
const BLOCKED_PECK_DAMAGE_PER_ROUND := GameTuning.BLOCKED_PECK_DAMAGE_PER_ROUND
const BLOCKED_PECK_DAMAGE_MIN := GameTuning.BLOCKED_PECK_DAMAGE_MIN
const CHEW_DAMAGE_BASE := GameTuning.CHEW_DAMAGE_BASE
const CHEW_DAMAGE_PER_ROUND := GameTuning.CHEW_DAMAGE_PER_ROUND
const CHEW_DAMAGE_MAX := GameTuning.CHEW_DAMAGE_MAX
const ENEMY_DIG_DAMAGE := GameTuning.ENEMY_DIG_DAMAGE
const SLIDE_IMPACT_GRAZE_DAMAGE := GameTuning.SLIDE_IMPACT_GRAZE_DAMAGE
const CHEW_COOLDOWN := GameTuning.CHEW_COOLDOWN
const CHEW_SHORTCUT_MIN_SAVING_CELLS := GameTuning.CHEW_SHORTCUT_MIN_SAVING_CELLS
const SQUISH_ANGER_CHANCE := GameTuning.SQUISH_ANGER_CHANCE
const ANGER_NO_PATH_DELAY := GameTuning.ANGER_NO_PATH_DELAY
const TIME_ANGER_CHANCE_PER_SECOND := GameTuning.TIME_ANGER_CHANCE_PER_SECOND
const WALL_KICK_QUOTA_RISK_CHANCE := GameTuning.WALL_KICK_QUOTA_RISK_CHANCE
const WALL_KICK_BONUS_BEES := GameTuning.WALL_KICK_BONUS_BEES
const BEE_MAX_MADNESS := GameTuning.BEE_MAX_MADNESS

# Canonical palette constants live in GamePalette.
const COLOR_BG := GamePalette.COLOR_BG
const COLOR_FLOOR := GamePalette.COLOR_FLOOR
const COLOR_GRID_LINE := GamePalette.COLOR_GRID_LINE
const COLOR_GRID_DOT := GamePalette.COLOR_GRID_DOT
const COLOR_BORDER_GREEN := GamePalette.COLOR_BORDER_GREEN
const COLOR_BORDER_LIGHT := GamePalette.COLOR_BORDER_LIGHT
const COLOR_BORDER_DARK := GamePalette.COLOR_BORDER_DARK
const COLOR_BORDER_EDGE := GamePalette.COLOR_BORDER_EDGE
const COLOR_HUD_TEXT := GamePalette.COLOR_HUD_TEXT
const COLOR_HUD_CREAM := GamePalette.COLOR_HUD_CREAM
const COLOR_HUD_ACCENT := GamePalette.COLOR_HUD_ACCENT
const COLOR_HUD_GREEN := GamePalette.COLOR_HUD_GREEN
const COLOR_HUD_DIM := GamePalette.COLOR_HUD_DIM
const COLOR_HUD_RED := GamePalette.COLOR_HUD_RED
const COLOR_HUD_GOLD := GamePalette.COLOR_HUD_GOLD
const COLOR_PANEL_BG := GamePalette.COLOR_PANEL_BG
const COLOR_PANEL_EDGE := GamePalette.COLOR_PANEL_EDGE
const COLOR_PANEL_EDGE_GOLD := GamePalette.COLOR_PANEL_EDGE_GOLD
const COLOR_BLOCK_RED := GamePalette.COLOR_BLOCK_RED
const COLOR_BLOCK_CREAM := GamePalette.COLOR_BLOCK_CREAM
const COLOR_BLOCK_SHARD := GamePalette.COLOR_BLOCK_SHARD
const COLOR_GOLD_SHARD := GamePalette.COLOR_GOLD_SHARD
const COLOR_PANGO_GREEN := GamePalette.COLOR_PANGO_GREEN
const COLOR_PANGO_DARK := GamePalette.COLOR_PANGO_DARK
const COLOR_PANGO_LIGHT := GamePalette.COLOR_PANGO_LIGHT
const COLOR_PANGO_BELLY := GamePalette.COLOR_PANGO_BELLY
const COLOR_PANGO_BEAK := GamePalette.COLOR_PANGO_BEAK
const COLOR_PANGO_OUTLINE := GamePalette.COLOR_PANGO_OUTLINE
const COLOR_OUTLINE := GamePalette.COLOR_OUTLINE
const BEE_COLOR := GamePalette.BEE_COLOR
const BEE_SHADE := GamePalette.BEE_SHADE
const ENEMY_COLORS := GamePalette.ENEMY_COLORS
const ENEMY_CHASE_COLOR := GamePalette.ENEMY_CHASE_COLOR
const ENEMY_STUN_COLOR := GamePalette.ENEMY_STUN_COLOR

static func next_volume_step(cur: float) -> float:
	return GameTuning.next_volume_step(cur)

static func round_speed_scale(round_num: int) -> float:
	return GameTuning.round_speed_scale(round_num)

static func blocked_peck_damage_for_round(round_num: int) -> float:
	return GameTuning.blocked_peck_damage_for_round(round_num)

static func chew_damage_for_round(round_num: int) -> float:
	return GameTuning.chew_damage_for_round(round_num)

# ---------------------------------------------------------------------------
# Drawing compatibility delegates (owner: GameDrawing)
# ---------------------------------------------------------------------------

static func hud_font() -> Font:
	return GameDrawing.hud_font()

static func svg_texture(sprite_name: String) -> Texture2D:
	return GameDrawing.svg_texture(sprite_name)

static func draw_svg_centered(canvas: CanvasItem, sprite_name: String, center: Vector2, size: Vector2, modulate: Color = Color.WHITE) -> void:
	GameDrawing.draw_svg_centered(canvas, sprite_name, center, size, modulate)

static func unit_circle(segments: int = 24) -> PackedVector2Array:
	return GameDrawing.unit_circle(segments)

static func draw_ellipse(canvas: CanvasItem, center: Vector2, radii: Vector2, color: Color, outline: Color = Color.TRANSPARENT, outline_w: float = 0.0, rot: float = 0.0, segments: int = 24) -> void:
	GameDrawing.draw_ellipse(canvas, center, radii, color, outline, outline_w, rot, segments)

static func make_card_style(bg: Color = COLOR_PANEL_BG, border: Color = COLOR_PANEL_EDGE, radius: int = 10, border_w: int = 2) -> StyleBoxFlat:
	return GameDrawing.make_card_style(bg, border, radius, border_w)
