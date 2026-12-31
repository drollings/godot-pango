extends GameOverlay

## Round Clear tally overlay: shows enemy crush & combo tallies, clear/time
## bonuses, and a live vector preview of the next round layout.

signal next_level
signal back_to_title

## Set by Main before add_child (mirrors reference project's bonus_info pattern).
var summary: Dictionary = {}

var _elapsed: float = 0.0
var _done: bool = false
var _next_config: LevelConfig = null
var _preview: LevelPreviewWidget = null
var _next_info_label: Label
var _tally_bar: UIBarWidget = null


func setup_overlay_context(context: OverlayContext) -> void:
	if context != null:
		summary = context.summary


func signal_bindings() -> Array[OverlayBinding]:
	return [
		OverlayBinding.new(&"next_level", OverlayBinding.Action.NEXT_ROUND),
		OverlayBinding.new(&"back_to_title", OverlayBinding.Action.BACK_TO_TITLE),
	]


func _ready() -> void:
	layer = 20
	_build()


func _build() -> void:
	if summary.is_empty():
		summary = _get_services().get_last_round_summary()

	_next_config = LevelCatalog.get_round_config(_next_round_number())

	var card := UIKit.make_overlay_shell(self, Rect2(170, 74, 940, 812), GamePalette.COLOR_HUD_GOLD, Color(0.05, 0.032, 0.018, 0.98), Color(0.03, 0.02, 0.005, 0.78), 16)

	card.add_child(UIKit.make_label("ROUND CLEAR!", Vector2(120, 22), 58, GamePalette.COLOR_HUD_GREEN, HORIZONTAL_ALIGNMENT_CENTER, 700, 7, 74))
	card.add_child(UIKit.make_icon_rect("pango_icon", Vector2(74, 74), Vector2(32, 24), true))
	card.add_child(UIKit.make_icon_rect("diamond_gem", Vector2(70, 70), Vector2(card.size.x - 102, 26), true))

	var rnum := int(summary.get("round", 1))
	var rname := String(summary.get("round_name", ""))
	card.add_child(UIKit.make_label("ROUND %02d  —  %s" % [rnum, rname], Vector2(60, 104), 22, GamePalette.COLOR_HUD_TEXT, HORIZONTAL_ALIGNMENT_CENTER, 820, 3, 32))

	# Left tally column inside card (local coords)
	var left_x := 56.0
	var row_y := 164.0
	_add_row(card, left_x, row_y, GamePalette.COLOR_HUD_TEXT, "BEES SQUISHED", "%d / %d" % [int(summary.get("enemies_crushed", 0)), int(summary.get("quota", 0))], GamePalette.COLOR_HUD_CREAM)
	_add_row(card, left_x, row_y + 44.0, GamePalette.COLOR_HUD_TEXT, "SQUISH & COMBO POINTS", "+%d" % int(summary.get("crush_points", 0)), GamePalette.COLOR_HUD_CREAM)
	_add_row(card, left_x, row_y + 88.0, GamePalette.COLOR_HUD_TEXT, "BEST PECK CHAIN", "x%d" % maxi(1, int(summary.get("best_chain", 1))), GamePalette.COLOR_HUD_GOLD)
	_add_row(card, left_x, row_y + 132.0, GamePalette.COLOR_HUD_TEXT, "DIAMOND BONUS  (+%d)" % int(summary.get("diamond_points", 0)), "x%d" % int(summary.get("diamond_bonuses", 0)), GamePalette.COLOR_HUD_ACCENT)
	_add_row(card, left_x, row_y + 176.0, GamePalette.COLOR_HUD_TEXT, "BLOCKS SHATTERED", "%d" % int(summary.get("blocks_shattered", 0)), GamePalette.COLOR_HUD_ACCENT)

	# Bonus sub-panel
	var bonus_box := Panel.new()
	bonus_box.position = Vector2(left_x - 14, row_y + 232.0)
	bonus_box.size = Vector2(490, 176)
	bonus_box.add_theme_stylebox_override("panel", GameDrawing.make_card_style(Color(0.06, 0.04, 0.02, 0.92), GamePalette.COLOR_PANEL_EDGE_GOLD, 10, 2))
	bonus_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(bonus_box)

	_add_row(bonus_box, 18, 12, GamePalette.COLOR_HUD_ACCENT, "ROUND CLEAR BONUS", "+%d" % int(summary.get("clear_bonus", 0)), GamePalette.COLOR_HUD_GREEN)
	_add_row(bonus_box, 18, 52, GamePalette.COLOR_HUD_ACCENT, "TIME BONUS  (%.1fs)" % float(summary.get("round_time", 0.0)), "+%d" % int(summary.get("time_bonus", 0)), GamePalette.COLOR_HUD_GREEN)
	_add_row(bonus_box, 18, 102, GamePalette.COLOR_HUD_TEXT, "TOTAL SCORE", "%06d" % int(summary.get("score_after_bonus", 0)), GamePalette.COLOR_HUD_GOLD, 24)

	# Right preview panel inside card
	var pv_panel := Panel.new()
	pv_panel.position = Vector2(578, row_y)
	pv_panel.size = Vector2(312, 428)
	pv_panel.add_theme_stylebox_override("panel", GameDrawing.make_card_style(Color(0.055, 0.036, 0.02, 0.96), GamePalette.COLOR_PANEL_EDGE, 10, 2))
	pv_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(pv_panel)

	pv_panel.add_child(UIKit.make_label("NEXT ROUND", Vector2(16, 12), 20, GamePalette.COLOR_HUD_ACCENT, HORIZONTAL_ALIGNMENT_CENTER, 280, 3, 30))
	var nr := _next_round_number()
	pv_panel.add_child(UIKit.make_label("%02d" % nr, Vector2(16, 42), 44, GamePalette.COLOR_HUD_GOLD, HORIZONTAL_ALIGNMENT_CENTER, 280, 4, 56))
	pv_panel.add_child(UIKit.make_label(_next_config.display_name if _next_config != null else "", Vector2(10, 100), 17, GamePalette.COLOR_HUD_CREAM, HORIZONTAL_ALIGNMENT_CENTER, 292, 2, 30))

	_preview = LevelPreviewWidget.new()
	_preview.position = Vector2(80, 136)
	_preview.size = Vector2(150, 170)
	pv_panel.add_child(_preview)
	_preview.configure_from(_next_config)

	var foe_count := _next_config.enemy_count if _next_config != null else 6
	var spd_scale := _next_config.get_speed_scale() if _next_config != null else 0.6
	var spd_tiles := _next_config.get_enemy_speed() if _next_config != null else 2.0
	var rule_txt := LevelSummaryText.block_impact_summary(_next_config) if _next_config != null else ""
	_next_info_label = UIKit.make_wrapped_label("FOES: %d\nSPEED: %d%% (%.2f t/s)\nRULE: %s" % [foe_count, int(roundi(spd_scale * 100.0)), spd_tiles, rule_txt], Vector2(18, 312), Vector2(280, 110), 13, GamePalette.COLOR_HUD_ACCENT)
	pv_panel.add_child(_next_info_label)

	# Continue button & auto-advance bar
	var next_cb := func(): _advance_now()
	var audio_port: AudioPort = audio if audio != null else LegacyGameServicesPorts.audio_bridge(_get_services())
	var next_btn := UIKit.make_button_with_audio("(%s) START ROUND %02d" % [UIKit.action_primary_key_name("action_peck"), nr], Rect2(190, 654, 560, 62), 23, GamePalette.COLOR_HUD_GREEN, next_cb, audio_port, true)
	card.add_child(next_btn)
	if next_btn.is_inside_tree():
		next_btn.grab_focus()
	else:
		next_btn.call_deferred("grab_focus")

	_tally_bar = UIKit.make_bar_widget(Rect2(290, 730, 360, 10), Color(0.08, 0.14, 0.18))
	card.add_child(_tally_bar.bg)
	_tally_bar.bg.visible = GameTuning.AUTO_ADVANCE_TALLY_SECONDS > 0.0


func _next_round_number() -> int:
	var svc := _get_services()
	if svc.is_game_manager_available():
		return svc.get_current_round() + 1
	return int(summary.get("round", 1)) + 1


func _add_row(parent: Control, x: float, y: float, caption_col: Color, caption: String, value: String, val_col: Color, fsize: int = 18) -> void:
	var region_w := 440.0
	parent.add_child(UIKit.make_label(caption, Vector2(x, y), fsize, caption_col, HORIZONTAL_ALIGNMENT_LEFT, 280, 2, 32))
	var vl := UIKit.make_label(value, Vector2(x + region_w - 180.0, y), fsize, val_col, HORIZONTAL_ALIGNMENT_RIGHT, 180, 3, 32)
	parent.add_child(vl)


func _process(delta: float) -> void:
	_elapsed += delta
	# Gentle reveal animation on bonus panel values (pure visual reveal, no score mutation).
	if _elapsed < 0.65:
		var tick_phase := int(_elapsed * 14.0)
		if tick_phase != int((_elapsed - delta) * 14.0):
			_get_services().play_sfx_named("TALLY", {"volume_db": -8.0})
	if GameTuning.AUTO_ADVANCE_TALLY_SECONDS > 0.0 and not _done:
		var frac := clampf(_elapsed / GameTuning.AUTO_ADVANCE_TALLY_SECONDS, 0.0, 1.0)
		if _tally_bar != null and is_instance_valid(_tally_bar.fill):
			_tally_bar.set_fraction(frac)
		if _elapsed >= GameTuning.AUTO_ADVANCE_TALLY_SECONDS:
			_get_services().play_sfx_named("UI_SELECT")
			_advance_now()


func _advance_now() -> void:
	if _done:
		return
	_done = true
	emit_signal("next_level")


func _input(event: InputEvent) -> void:
	if _done:
		return
	# The peck action (whatever key/button it is bound to) starts the next
	# round, replacing Enter/ui_accept. Works for keyboard and gamepad alike.
	if event.is_action_pressed("action_peck"):
		if not _done:
			_get_services().play_sfx_named("UI_SELECT")
		_advance_now()
		_consume_input_event()
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.is_echo():
			if ke.keycode == KEY_T:
				_done = true
				emit_signal("back_to_title")
				_consume_input_event()


class LevelPreviewWidget:
	extends Control
	var _layout: ParsedLayout = null

	func configure_from(cfg: LevelConfig) -> void:
		if cfg == null:
			return
		var result := cfg.parse_layout_typed()
		_layout = result.layout if result.is_ok() else null
		queue_redraw()

	func _draw() -> void:
		if _layout == null:
			return
		var w := _layout.width
		var h := _layout.height
		var cs := minf(size.x / float(w), size.y / float(h))
		var origin := Vector2((size.x - cs * float(w)) * 0.5, (size.y - cs * float(h)) * 0.5)
		draw_rect(Rect2(origin, Vector2(w, h) * cs), GamePalette.COLOR_FLOOR)
		for y in range(h):
			for x in range(w):
				if _layout.walls[y * w + x] == 1:
					draw_rect(Rect2(origin + Vector2(x, y) * cs, Vector2(cs, cs)), GamePalette.COLOR_BORDER_GREEN)
		for ci in _layout.block_cells:
			draw_rect(Rect2(origin + Vector2(ci) * cs + Vector2(1, 1), Vector2(cs - 2, cs - 2)), GamePalette.COLOR_BLOCK_RED)
		for dc in _layout.diamond_cells:
			draw_rect(Rect2(origin + Vector2(dc) * cs + Vector2(1, 1), Vector2(cs - 2, cs - 2)), GamePalette.COLOR_BLOCK_CREAM)
		for ec in _layout.enemy_spawns:
			draw_circle(origin + (Vector2(ec) + Vector2(0.5, 0.5)) * cs, cs * 0.3, GamePalette.BEE_COLOR)
		var pc := _layout.player_spawn
		draw_circle(origin + (Vector2(pc) + Vector2(0.5, 0.5)) * cs, cs * 0.36, GamePalette.COLOR_PANGO_GREEN)


func _consume_input_event() -> void:
	UIKit.consume_input_event(self)
