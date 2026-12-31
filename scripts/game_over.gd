extends GameOverlay

signal restart_game
signal back_to_title

var _title_label: Label
var _new_high_label: Label
var _flash_time: float = 0.0
var _emitted: bool = false


func signal_bindings() -> Array[OverlayBinding]:
	return [
		OverlayBinding.new(&"restart_game", OverlayBinding.Action.RESTART_GAME),
		OverlayBinding.new(&"back_to_title", OverlayBinding.Action.BACK_TO_TITLE),
	]


func _ready() -> void:
	layer = 20
	_build()


func _build() -> void:
	var svc := _get_services()
	var score := svc.get_score()
	var hs := svc.get_high_score() if svc.is_game_manager_available() else score
	var rnd := svc.get_current_round()
	var crushed := svc.get_total_enemies_crushed()
	var best_chain := svc.get_best_chain_run()
	var dia := svc.get_diamond_bonuses_run()
	var prev_hs := svc.get_high_score_at_run_start()
	var is_new_high := score > prev_hs and score > 0

	var card := UIKit.make_overlay_shell(self, Rect2(300, 96, 680, 768), GamePalette.COLOR_HUD_RED, Color(0.06, 0.028, 0.018, 0.97), Color(0.03, 0.015, 0.005, 0.82), 16)

	_title_label = UIKit.make_label("GAME OVER", Vector2(40, 28), 64, GamePalette.COLOR_HUD_RED, HORIZONTAL_ALIGNMENT_CENTER, 600, 8, 82)
	card.add_child(_title_label)
	var p_tr := UIKit.make_icon_rect("pango_icon", Vector2(76, 76), Vector2(28, 30), true)
	p_tr.modulate = Color(0.65, 0.85, 0.7, 0.85)
	card.add_child(p_tr)
	card.add_child(UIKit.make_icon_rect("bee_icon", Vector2(76, 76), Vector2(card.size.x - 104, 30), true))

	_new_high_label = UIKit.make_label("NEW HIGH SCORE!" if is_new_high else " ", Vector2(40, 124), 26, GamePalette.COLOR_HUD_GOLD, HORIZONTAL_ALIGNMENT_CENTER, 600, 4, 40)
	card.add_child(_new_high_label)

	var y := 154.0
	_add_line(card, "FINAL SCORE", "%06d" % score, y, 42, GamePalette.COLOR_HUD_TEXT)
	_add_line(card, "HIGH SCORE", "%06d" % hs, y + 56.0, 42, GamePalette.COLOR_HUD_GOLD)

	var stats_panel := Panel.new()
	stats_panel.position = Vector2(84, y + 122.0)
	stats_panel.size = Vector2(512, 196)
	stats_panel.add_theme_stylebox_override("panel", GameDrawing.make_card_style(Color(0.045, 0.03, 0.016, 0.94), GamePalette.COLOR_PANEL_EDGE, 10, 2))
	stats_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(stats_panel)
	_add_line(stats_panel, "ROUND REACHED", "%02d" % rnd, 14, 19, GamePalette.COLOR_HUD_ACCENT)
	_add_line(stats_panel, "BEES SQUISHED", "%d" % crushed, 56, 19, GamePalette.COLOR_HUD_CREAM)
	_add_line(stats_panel, "BEST PECK CHAIN", "x%d" % maxi(1, best_chain), 98, 19, GamePalette.COLOR_HUD_GOLD)
	_add_line(stats_panel, "DIAMOND BONUSES", "%d" % dia, 140, 19, GamePalette.COLOR_HUD_ACCENT)

	var again_cb := func(): _restart()
	var audio_port: AudioPort = audio if audio != null else LegacyGameServicesPorts.audio_bridge(_get_services())
	var again_btn := UIKit.make_button_with_audio("(%s) PLAY AGAIN" % UIKit.action_primary_key_name("action_peck"), Rect2(110, 536, 460, 60), 23, GamePalette.COLOR_HUD_GREEN, again_cb, audio_port, true)
	card.add_child(again_btn)
	var title_cb := func(): _to_title()
	var title_btn := UIKit.make_button_with_audio("(ESC) QUIT TO MAIN", Rect2(110, 614, 460, 56), 21, GamePalette.COLOR_HUD_ACCENT, title_cb, audio_port, true)
	card.add_child(title_btn)
	if again_btn.is_inside_tree():
		again_btn.grab_focus()
	else:
		again_btn.call_deferred("grab_focus")


func _add_line(parent: Control, cap: String, val: String, y: float, fsize: int, col: Color) -> void:
	parent.add_child(UIKit.make_label(cap, Vector2(28, y), fsize - 2, GamePalette.COLOR_HUD_ACCENT, HORIZONTAL_ALIGNMENT_LEFT, 240, 2, 36))
	parent.add_child(UIKit.make_label(val, Vector2(280, y), fsize, col, HORIZONTAL_ALIGNMENT_RIGHT, 200, 3, 38))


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
	# The peck action (whatever key/button it is bound to) plays again,
	# replacing R/Enter/ui_accept. Works for keyboard and gamepad alike.
	if event.is_action_pressed("action_peck"):
		_restart()
		_consume_input_event()
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.is_echo():
			match ke.keycode:
				KEY_Q, KEY_ESCAPE:
					_to_title()
					_consume_input_event()


func _consume_input_event() -> void:
	UIKit.consume_input_event(self)
