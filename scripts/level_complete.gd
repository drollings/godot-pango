extends CanvasLayer

## Round Clear tally overlay: shows enemy crush & combo tallies, clear/time
## bonuses, and a live vector preview of the next round layout.

signal next_level
signal back_to_title

## Set by Main before add_child (mirrors reference project's bonus_info pattern).
var summary: Dictionary = {}

var _elapsed: float = 0.0
var _done: bool = false
var _value_labels: Dictionary = {}
var _next_config: LevelConfig = null
var _preview: LevelPreviewWidget = null
var _next_info_label: Label
var _tally_bar: Dictionary = {}

func _ready() -> void:
	layer = 20
	_build()

func _build() -> void:
	if summary.is_empty():
		var gm = GameConfig.gm()
		if gm != null:
			summary = gm.get("last_round_summary") as Dictionary

	_next_config = LevelCatalog.get_round_config(_next_round_number())

	var root_c := Control.new()
	root_c.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_c.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root_c)

	var dim := ColorRect.new()
	dim.size = GameConfig.DESIGN_SIZE
	dim.color = Color(0.03, 0.02, 0.005, 0.78)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_c.add_child(dim)

	var card := UIKit.make_panel(Rect2(170, 74, 940, 812), GameConfig.COLOR_HUD_GOLD, Color(0.05, 0.032, 0.018, 0.98), 16)
	root_c.add_child(card)

	card.add_child(UIKit.make_label("ROUND CLEAR!", Vector2(120, 22), 58, GameConfig.COLOR_HUD_GREEN, HORIZONTAL_ALIGNMENT_CENTER, 700, 7, 74))
	card.add_child(UIKit.make_icon_rect("pango_icon", Vector2(74, 74), Vector2(32, 24), true))
	card.add_child(UIKit.make_icon_rect("diamond_gem", Vector2(70, 70), Vector2(card.size.x - 102, 26), true))

	var rnum := int(summary.get("round", 1))
	var rname := String(summary.get("round_name", ""))
	card.add_child(UIKit.make_label("ROUND %02d  —  %s" % [rnum, rname], Vector2(60, 104), 22, GameConfig.COLOR_HUD_TEXT, HORIZONTAL_ALIGNMENT_CENTER, 820, 3, 32))

	# Left tally column inside card (local coords)
	var left_x := 56.0
	var row_y := 164.0
	_add_row(card, left_x, row_y, "TALLY_CRUSH", "BEES SQUISHED", "%d / %d" % [int(summary.get("enemies_crushed", 0)), int(summary.get("quota", 0))], GameConfig.COLOR_HUD_CREAM)
	_add_row(card, left_x, row_y + 44.0, "TALLY_POINTS", "SQUISH & COMBO POINTS", "+%d" % int(summary.get("crush_points", 0)), GameConfig.COLOR_HUD_CREAM)
	_add_row(card, left_x, row_y + 88.0, "TALLY_CHAIN", "BEST PECK CHAIN", "x%d" % maxi(1, int(summary.get("best_chain", 1))), GameConfig.COLOR_HUD_GOLD)
	_add_row(card, left_x, row_y + 132.0, "TALLY_DIA", "DIAMOND BONUS  (+%d)" % int(summary.get("diamond_points", 0)), "x%d" % int(summary.get("diamond_bonuses", 0)), GameConfig.COLOR_HUD_ACCENT)
	_add_row(card, left_x, row_y + 176.0, "TALLY_ICE", "BLOCKS SHATTERED", "%d" % int(summary.get("blocks_shattered", 0)), GameConfig.COLOR_HUD_ACCENT)

	# Bonus sub-panel
	var bonus_box := Panel.new()
	bonus_box.position = Vector2(left_x - 14, row_y + 232.0)
	bonus_box.size = Vector2(490, 176)
	bonus_box.add_theme_stylebox_override("panel", GameConfig.make_card_style(Color(0.06, 0.04, 0.02, 0.92), GameConfig.COLOR_PANEL_EDGE_GOLD, 10, 2))
	bonus_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(bonus_box)

	_add_row(bonus_box, 18, 12, "TALLY_CLEAR_B", "ROUND CLEAR BONUS", "+%d" % int(summary.get("clear_bonus", 0)), GameConfig.COLOR_HUD_GREEN)
	_add_row(bonus_box, 18, 52, "TALLY_TIME_B", "TIME BONUS  (%.1fs)" % float(summary.get("round_time", 0.0)), "+%d" % int(summary.get("time_bonus", 0)), GameConfig.COLOR_HUD_GREEN)
	_add_row(bonus_box, 18, 102, "TALLY_TOTAL", "TOTAL SCORE", "%06d" % int(summary.get("score_after_bonus", 0)), GameConfig.COLOR_HUD_GOLD, 24)

	# Right preview panel inside card
	var pv_panel := Panel.new()
	pv_panel.position = Vector2(578, row_y)
	pv_panel.size = Vector2(312, 428)
	pv_panel.add_theme_stylebox_override("panel", GameConfig.make_card_style(Color(0.055, 0.036, 0.02, 0.96), GameConfig.COLOR_PANEL_EDGE, 10, 2))
	pv_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(pv_panel)

	pv_panel.add_child(UIKit.make_label("NEXT ROUND", Vector2(16, 12), 20, GameConfig.COLOR_HUD_ACCENT, HORIZONTAL_ALIGNMENT_CENTER, 280, 3, 30))
	var nr := _next_round_number()
	pv_panel.add_child(UIKit.make_label("%02d" % nr, Vector2(16, 42), 44, GameConfig.COLOR_HUD_GOLD, HORIZONTAL_ALIGNMENT_CENTER, 280, 4, 56))
	pv_panel.add_child(UIKit.make_label(_next_config.display_name if _next_config != null else "", Vector2(10, 100), 17, GameConfig.COLOR_HUD_CREAM, HORIZONTAL_ALIGNMENT_CENTER, 292, 2, 30))

	_preview = LevelPreviewWidget.new()
	_preview.position = Vector2(80, 136)
	_preview.size = Vector2(150, 170)
	pv_panel.add_child(_preview)
	_preview.configure_from(_next_config)

	var foe_count := _next_config.enemy_count if _next_config != null else 6
	var spd_scale := _next_config.get_speed_scale() if _next_config != null else 0.6
	var spd_tiles := _next_config.get_enemy_speed() if _next_config != null else 2.0
	var rule_txt := _next_config.get_block_impact_summary() if _next_config != null else ""
	_next_info_label = UIKit.make_wrapped_label("FOES: %d\nSPEED: %d%% (%.2f t/s)\nRULE: %s" % [foe_count, int(roundi(spd_scale * 100.0)), spd_tiles, rule_txt], Vector2(18, 312), Vector2(280, 110), 13, GameConfig.COLOR_HUD_ACCENT)
	pv_panel.add_child(_next_info_label)

	# Continue button & auto-advance bar
	var next_btn := UIKit.make_button("START ROUND %02d   (ENTER / SPACE)" % nr, Rect2(190, 654, 560, 62), 23, GameConfig.COLOR_HUD_GREEN, func():
		_advance_now()
	)
	card.add_child(next_btn)

	_tally_bar = UIKit.make_bar(Rect2(290, 730, 360, 10), Color(0.08, 0.14, 0.18), GameConfig.COLOR_HUD_GREEN)
	card.add_child(_tally_bar["bg"])
	(_tally_bar["bg"] as ColorRect).visible = GameConfig.AUTO_ADVANCE_TALLY_SECONDS > 0.0

	card.add_child(UIKit.make_label("Bonus points have been added to your score.  Press T for title.", Vector2(60, 756), 14, GameConfig.COLOR_HUD_DIM, HORIZONTAL_ALIGNMENT_CENTER, 820, 2, 28))

func _next_round_number() -> int:
	var gm = GameConfig.gm()
	if gm != null:
		return int(gm.get("current_round")) + 1
	return int(summary.get("round", 1)) + 1

func _add_row(parent: Control, x: float, y: float, key: String, caption: String, value: String, val_col: Color, fsize: int = 18) -> void:
	var region_w := 440.0
	parent.add_child(UIKit.make_label(caption, Vector2(x, y), fsize, GameConfig.COLOR_HUD_ACCENT if key.begins_with("TALLY_CLEAR") or key.begins_with("TALLY_TIME") else GameConfig.COLOR_HUD_TEXT, HORIZONTAL_ALIGNMENT_LEFT, 280, 2, 32))
	var vl := UIKit.make_label(value, Vector2(x + region_w - 180.0, y), fsize, val_col, HORIZONTAL_ALIGNMENT_RIGHT, 180, 3, 32)
	parent.add_child(vl)
	_value_labels[key] = vl

func _process(delta: float) -> void:
	_elapsed += delta
	# Gentle reveal animation on bonus panel values (pure visual reveal, no score mutation).
	if _elapsed < 0.65:
		var tick_phase := int(_elapsed * 14.0)
		if tick_phase != int((_elapsed - delta) * 14.0):
			GameConfig.play_sfx_named("TALLY", {"volume_db": -8.0})
	if GameConfig.AUTO_ADVANCE_TALLY_SECONDS > 0.0 and not _done:
		var frac := clampf(_elapsed / GameConfig.AUTO_ADVANCE_TALLY_SECONDS, 0.0, 1.0)
		if _tally_bar.has("fill") and is_instance_valid(_tally_bar["fill"]):
			(_tally_bar["fill"] as ColorRect).size.x = float(_tally_bar["full_w"]) * frac
		if _elapsed >= GameConfig.AUTO_ADVANCE_TALLY_SECONDS:
			_advance_now()

func _advance_now() -> void:
	if _done:
		return
	_done = true
	GameConfig.play_sfx_named("UI_SELECT")
	emit_signal("next_level")

func _input(event: InputEvent) -> void:
	if _done:
		return
	if event.is_action_pressed("ui_accept"):
		_advance_now()
		_consume_input_event()
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.is_echo():
			if ke.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_Z, KEY_X]:
				_advance_now()
				_consume_input_event()
			elif ke.keycode == KEY_T:
				_done = true
				emit_signal("back_to_title")
				_consume_input_event()


class LevelPreviewWidget extends Control:
	var _data: Dictionary = {}
	var _diamonds: Array = []

	func configure_from(cfg: LevelConfig) -> void:
		if cfg == null:
			return
		_data = cfg.parse_layout()
		_diamonds = _data["diamond_cells"]
		queue_redraw()

	func _draw() -> void:
		if _data.is_empty():
			return
		var w := int(_data["width"])
		var h := int(_data["height"])
		var cs := minf(size.x / float(w), size.y / float(h))
		var origin := Vector2((size.x - cs * float(w)) * 0.5, (size.y - cs * float(h)) * 0.5)
		draw_rect(Rect2(origin, Vector2(w, h) * cs), GameConfig.COLOR_FLOOR)
		var walls: PackedByteArray = _data["walls"]
		for y in range(h):
			for x in range(w):
				if walls[y * w + x] == 1:
					draw_rect(Rect2(origin + Vector2(x, y) * cs, Vector2(cs, cs)), GameConfig.COLOR_BORDER_GREEN)
		for c in (_data["block_cells"] as Array):
			var ci: Vector2i = c
			draw_rect(Rect2(origin + Vector2(ci) * cs + Vector2(1, 1), Vector2(cs - 2, cs - 2)), GameConfig.COLOR_BLOCK_RED)
		for c in _diamonds:
			var dc: Vector2i = c
			draw_rect(Rect2(origin + Vector2(dc) * cs + Vector2(1, 1), Vector2(cs - 2, cs - 2)), GameConfig.COLOR_BLOCK_CREAM)
		for c in (_data["enemy_spawns"] as Array):
			var ec: Vector2i = c
			draw_circle(origin + (Vector2(ec) + Vector2(0.5, 0.5)) * cs, cs * 0.3, GameConfig.BEE_COLOR)
		var pc: Vector2i = _data["player_spawn"]
		draw_circle(origin + (Vector2(pc) + Vector2(0.5, 0.5)) * cs, cs * 0.36, GameConfig.COLOR_PANGO_GREEN)

func _consume_input_event() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()
