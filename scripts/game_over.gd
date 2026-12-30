extends CanvasLayer

signal restart_game
signal back_to_title

var _title_label: Label
var _new_high_label: Label
var _flash_time: float = 0.0
var _emitted: bool = false

func _ready() -> void:
	layer = 20
	_build()

func _build() -> void:
	var gm = GameConfig.gm()
	var score := int(gm.get("score")) if gm != null else 0
	var hs := int(gm.get("high_score")) if gm != null else score
	var rnd := int(gm.get("current_round")) if gm != null else 1
	var crushed := int(gm.get("total_enemies_crushed")) if gm != null else 0
	var best_chain := int(gm.get("best_chain_run")) if gm != null else 0
	var dia := int(gm.get("diamond_bonuses_run")) if gm != null else 0
	var prev_hs := int(gm.get("high_score_at_run_start")) if gm != null else 0
	var is_new_high := score > prev_hs and score > 0

	var root_c := Control.new()
	root_c.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_c.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root_c)

	var dim := ColorRect.new()
	dim.size = GameConfig.DESIGN_SIZE
	dim.color = Color(0.03, 0.015, 0.005, 0.82)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_c.add_child(dim)

	var card := UIKit.make_panel(Rect2(300, 96, 680, 768), GameConfig.COLOR_HUD_RED, Color(0.06, 0.028, 0.018, 0.97), 16)
	root_c.add_child(card)

	_title_label = UIKit.make_label("GAME OVER", Vector2(40, 28), 64, GameConfig.COLOR_HUD_RED, HORIZONTAL_ALIGNMENT_CENTER, 600, 8, 82)
	card.add_child(_title_label)
	var p_tr := UIKit.make_icon_rect("pango_icon", Vector2(76, 76), Vector2(28, 30), true)
	p_tr.modulate = Color(0.65, 0.85, 0.7, 0.85)
	card.add_child(p_tr)
	card.add_child(UIKit.make_icon_rect("bee_icon", Vector2(76, 76), Vector2(card.size.x - 104, 30), true))

	_new_high_label = UIKit.make_label("NEW HIGH SCORE!" if is_new_high else " ", Vector2(40, 124), 26, GameConfig.COLOR_HUD_GOLD, HORIZONTAL_ALIGNMENT_CENTER, 600, 4, 40)
	card.add_child(_new_high_label)

	var y := 188.0
	_add_line(card, "FINAL SCORE", "%06d" % score, y, 28, GameConfig.COLOR_HUD_TEXT)
	_add_line(card, "HIGH SCORE", "%06d" % hs, y + 56.0, 24, GameConfig.COLOR_HUD_GOLD)

	var stats_panel := Panel.new()
	stats_panel.position = Vector2(84, y + 122.0)
	stats_panel.size = Vector2(512, 196)
	stats_panel.add_theme_stylebox_override("panel", GameConfig.make_card_style(Color(0.045, 0.03, 0.016, 0.94), GameConfig.COLOR_PANEL_EDGE, 10, 2))
	stats_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(stats_panel)
	_add_line(stats_panel, "ROUND REACHED", "%02d" % rnd, 14, 19, GameConfig.COLOR_HUD_ACCENT)
	_add_line(stats_panel, "BEES SQUISHED", "%d" % crushed, 56, 19, GameConfig.COLOR_HUD_CREAM)
	_add_line(stats_panel, "BEST PECK CHAIN", "x%d" % maxi(1, best_chain), 98, 19, GameConfig.COLOR_HUD_GOLD)
	_add_line(stats_panel, "DIAMOND BONUSES", "%d" % dia, 140, 19, GameConfig.COLOR_HUD_ACCENT)

	var again_btn := UIKit.make_button("PLAY AGAIN   (ENTER / R)", Rect2(110, 536, 460, 60), 23, GameConfig.COLOR_HUD_GREEN, func():
		_restart()
	)
	card.add_child(again_btn)
	var title_btn := UIKit.make_button("TITLE SCREEN   (T)", Rect2(110, 614, 460, 56), 21, GameConfig.COLOR_HUD_ACCENT, func():
		_to_title()
	)
	card.add_child(title_btn)

	card.add_child(UIKit.make_label("Press ENTER, SPACE, or R for instant restart.", Vector2(40, 694), 15, GameConfig.COLOR_HUD_DIM, HORIZONTAL_ALIGNMENT_CENTER, 600, 2, 30))

func _add_line(parent: Control, cap: String, val: String, y: float, fsize: int, col: Color) -> void:
	parent.add_child(UIKit.make_label(cap, Vector2(28, y), fsize - 2, GameConfig.COLOR_HUD_ACCENT, HORIZONTAL_ALIGNMENT_LEFT, 260, 2, 36))
	parent.add_child(UIKit.make_label(val, Vector2(280, y), fsize, col, HORIZONTAL_ALIGNMENT_RIGHT, 220, 3, 38))

func _process(delta: float) -> void:
	_flash_time += delta
	if _new_high_label != null and _new_high_label.text != " ":
		_new_high_label.modulate.a = 0.65 + 0.35 * sin(_flash_time * 7.0)

func _restart() -> void:
	if _emitted:
		return
	_emitted = true
	emit_signal("restart_game")

func _to_title() -> void:
	if _emitted:
		return
	_emitted = true
	emit_signal("back_to_title")

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_accept"):
		_restart()
		_consume_input_event()
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.is_echo():
			match ke.keycode:
				KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_R, KEY_Z, KEY_X:
					_restart()
					_consume_input_event()
				KEY_T, KEY_ESCAPE:
					_to_title()
					_consume_input_event()

func _consume_input_event() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()
