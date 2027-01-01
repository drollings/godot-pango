class_name GamePalette
extends RefCounted

## Canonical warm Pango palette constants.
## Canonical owner for palette constants.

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

const COLOR_PLAYER_LINE := Color("7a4b12")
const COLOR_PLAYER_PUPIL := Color("10160c")
const COLOR_PLAYER_SHADOW := Color(0, 0, 0, 0.5)
const COLOR_PLAYER_INVULN_ARC := Color(0.6, 1.0, 0.65, 0.42)
const COLOR_PLAYER_INVULN_RING := Color(1.0, 0.94, 0.55, 1.0)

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
const COLOR_ENEMY_SHADOW := Color(0, 0, 0, 0.48)
const COLOR_ENEMY_RING_DARK := Color(0.12, 0.06, 0.01, 0.7)
const COLOR_ENEMY_ANGRY_FLUSH := Color("ff7a3c")
const COLOR_ENEMY_ANGRY_BAND := Color("c65a2e")
const COLOR_ENEMY_EYE_CREAM := Color("fffbe6")
const COLOR_ENEMY_PUPIL := Color("2c1706")
const COLOR_ENEMY_WING := Color(1.0, 0.97, 0.78)
const COLOR_ENEMY_WING_FRONT := Color(1.0, 0.96, 0.75)
const COLOR_ENEMY_BODY_HIGHLIGHT := Color(1.0, 0.99, 0.86, 0.8)
const COLOR_ENEMY_BACK_HIGHLIGHT := Color(1.0, 0.99, 0.88, 0.8)
const COLOR_ENEMY_CHASE_CHEEK := Color(1.0, 0.45, 0.2, 0.45)
const COLOR_ENEMY_CHASE_CHEEK_FRONT := Color(1.0, 0.45, 0.2, 0.42)
const COLOR_ENEMY_STUN_HALO := Color(1.0, 0.88, 0.4, 1.0)
const COLOR_ENEMY_SHELL_CRACK := Color(1, 0.97, 0.8, 0.92)
const COLOR_ENEMY_SHELL_BG := Color(1.0, 0.48, 0.36, 1.0)
const COLOR_ENEMY_SHELL_BORDER := Color(1.0, 0.94, 0.6, 0.92)
const COLOR_ENEMY_CHASE_HALO := Color(1.0, 0.55, 0.12, 1.0)
const COLOR_DEBUG_OUTLINE := Color(0, 0, 0, 0.9)
const COLOR_EFFECT_TEXT_OUTLINE := Color(0.01, 0.03, 0.06, 0.92)

const COLOR_BG_GLOW := Color(0.45, 0.22, 0.06, 1.0)
const COLOR_BG_OLIVE_DOT := Color(0.32, 0.36, 0.12, 0.22)
const COLOR_GRID_SHADOW := Color(0, 0, 0, 0.55)
const COLOR_HATCH_RETICLE := Color(1.0, 0.82, 0.3, 0.42)
const COLOR_EFFECT_BLOCK_RING := Color(1.0, 0.86, 0.45, 0.85)
const COLOR_HATCH_AMBER := Color(1.0, 0.74, 0.22, 1.0)
const COLOR_HATCH_LOCKED := Color(1.0, 0.32, 0.28, 1.0)
const COLOR_HATCH_RING_SHADOW := Color(0.05, 0.2, 0.3, 0.5)
const COLOR_DIG_ALERT := Color(1.0, 0.42, 0.25, 1.0)
const COLOR_CRACK_OUTLINE := Color(0.32, 0.05, 0.08, 0.9)
const COLOR_SLIDE_STREAK := Color(1.0, 0.92, 0.6, 1.0)
const COLOR_PUFF_RED := Color(1.0, 0.5, 0.5)
const COLOR_PUFF_ORANGE := Color(1.0, 0.7, 0.4)
const COLOR_FLASH_CLEAR := Color(1.0, 1.0, 1.0, 0.0)
const COLOR_FLASH_WHITE := Color(1.0, 0.86, 0.3, 0.16)
const COLOR_ENEMY_TELEGRAPH_RING := Color(1.0, 0.78, 0.28, 1.0)

# UI surfaces and control-pane colors.
const COLOR_UI_TOP_BG := Color(0.04, 0.028, 0.012, 0.98)
const COLOR_UI_EXTRA_BAR_BG := Color(0.05, 0.11, 0.16)
const COLOR_UI_SPEED_OFF := Color(0.1, 0.2, 0.25)
const COLOR_UI_SPEED_DIM := Color(0.16, 0.11, 0.06)
const COLOR_UI_CALLOUT_BG := Color(0.02, 0.04, 0.07, 0.86)
const COLOR_UI_PIP_DIM := Color(0.35, 0.35, 0.42, 0.55)
const COLOR_UI_TITLE_BG := Color(0.048, 0.032, 0.018, 0.96)
const COLOR_UI_TITLE_DIM := Color(0.03, 0.02, 0.008, 0.62)
const COLOR_UI_TITLE_HEADER := Color(0.08, 0.12, 0.035, 0.8)
const COLOR_UI_PAUSE_BG := Color(0.05, 0.032, 0.018, 0.97)
const COLOR_UI_PAUSE_DIM := Color(0.03, 0.018, 0.005, 0.68)
const COLOR_UI_GAMEOVER_BG := Color(0.06, 0.028, 0.018, 0.97)
const COLOR_UI_GAMEOVER_DIM := Color(0.03, 0.015, 0.005, 0.82)
const COLOR_UI_PANGO_DIM := Color(0.65, 0.85, 0.7, 0.85)
const COLOR_UI_STATS_BG := Color(0.045, 0.03, 0.016, 0.94)
const COLOR_UI_LEVEL_BG := Color(0.05, 0.032, 0.018, 0.98)
const COLOR_UI_LEVEL_DIM := Color(0.03, 0.02, 0.005, 0.78)
const COLOR_UI_BONUS_BG := Color(0.06, 0.04, 0.02, 0.92)
const COLOR_UI_PREVIEW_BG := Color(0.055, 0.036, 0.02, 0.96)
const COLOR_UI_TALLY_BG := Color(0.08, 0.14, 0.18)
const COLOR_UI_LABEL_OUTLINE := Color(0.01, 0.02, 0.04, 0.94)
const COLOR_UI_LABEL_OUTLINE_ALT := Color(0.01, 0.02, 0.04, 0.92)
const COLOR_UI_BUTTON_PRESSED_TEXT := Color("061a10")
const COLOR_UI_BUTTON_BG := Color(0.06, 0.04, 0.02, 0.97)
const COLOR_UI_BUTTON_HOVER_BG := Color(0.12, 0.085, 0.04, 0.98)


static func with_alpha(color: Color, alpha: float) -> Color:
	return Color(color.r, color.g, color.b, alpha)
