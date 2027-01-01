extends GameOverlay

signal restart_game
signal back_to_title

var _title_label: Label
var _new_high_label: Label
var _flash_time: float = 0.0
var _emitted: bool = false
var _menu: OverlayMenu = null


func signal_bindings() -> Array[OverlayBinding]:
	return [
		OverlayBinding.new(&"restart_game", OverlayBinding.Action.RESTART_GAME),
		OverlayBinding.new(&"back_to_title", OverlayBinding.Action.BACK_TO_TITLE),
	]


func _ready() -> void:
	layer = 20
	_build()


func _build() -> void:
	var run_port := _run_port()
	var available := run_port != null and run_port.has_run_state()
	var score := run_port.get_score() if run_port != null else 0
	var hs := run_port.get_high_score() if available else score
	var rnd := run_port.get_current_round() if run_port != null else 1
	var crushed := run_port.get_total_enemies_crushed() if run_port != null else 0
	var best_chain := run_port.get_best_chain_run() if run_port != null else 0
	var dia := run_port.get_diamond_bonuses_run() if run_port != null else 0
	var prev_hs := run_port.get_high_score_at_run_start() if run_port != null else 0
	var is_new_high := score > prev_hs and score > 0

	var card := UIKit.make_overlay_shell(self, Rect2(300, 96, 680, 768), GamePalette.COLOR_HUD_RED, GamePalette.COLOR_UI_GAMEOVER_BG, GamePalette.COLOR_UI_GAMEOVER_DIM, 16)

	_title_label = UIKit.make_label("GAME OVER", Vector2(40, 28), 64, GamePalette.COLOR_HUD_RED, HORIZONTAL_ALIGNMENT_CENTER, 600, 8, 82)
	card.add_child(_title_label)
	var p_tr := UIKit.make_icon_rect("pango_icon", Vector2(76, 76), Vector2(28, 30), true)
	p_tr.modulate = GamePalette.COLOR_UI_PANGO_DIM
	card.add_child(p_tr)
	card.add_child(UIKit.make_icon_rect("bee_icon", Vector2(76, 76), Vector2(card.size.x - 104, 30), true))

	_new_high_label = UIKit.make_label("NEW HIGH SCORE!" if is_new_high else " ", Vector2(40, 124), 26, GamePalette.COLOR_HUD_GOLD, HORIZONTAL_ALIGNMENT_CENTER, 600, 4, 40)
	card.add_child(_new_high_label)

	var y := 154.0
	UIKit.make_stat_row(card, "FINAL SCORE", "%06d" % score, Rect2(28, y, 240, 36), Rect2(280, y, 200, 38), 40, 42, GamePalette.COLOR_HUD_ACCENT, GamePalette.COLOR_HUD_TEXT)
	UIKit.make_stat_row(card, "HIGH SCORE", "%06d" % hs, Rect2(28, y + 56.0, 240, 36), Rect2(280, y + 56.0, 200, 38), 40, 42, GamePalette.COLOR_HUD_ACCENT, GamePalette.COLOR_HUD_GOLD)

	var stats_panel := Panel.new()
	stats_panel.position = Vector2(84, y + 122.0)
	stats_panel.size = Vector2(512, 196)
	stats_panel.add_theme_stylebox_override("panel", GameDrawing.make_card_style(GamePalette.COLOR_UI_STATS_BG, GamePalette.COLOR_PANEL_EDGE, 10, 2))
	stats_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(stats_panel)
	UIKit.make_stat_row(stats_panel, "ROUND REACHED", "%02d" % rnd, Rect2(28, 14, 240, 36), Rect2(280, 14, 200, 38), 17, 19, GamePalette.COLOR_HUD_ACCENT, GamePalette.COLOR_HUD_ACCENT)
	UIKit.make_stat_row(stats_panel, "BEES SQUISHED", "%d" % crushed, Rect2(28, 56, 240, 36), Rect2(280, 56, 200, 38), 17, 19, GamePalette.COLOR_HUD_ACCENT, GamePalette.COLOR_HUD_CREAM)
	UIKit.make_stat_row(stats_panel, "BEST KICK CHAIN", "x%d" % maxi(1, best_chain), Rect2(28, 98, 240, 36), Rect2(280, 98, 200, 38), 17, 19, GamePalette.COLOR_HUD_ACCENT, GamePalette.COLOR_HUD_GOLD)
	UIKit.make_stat_row(stats_panel, "DIAMOND BONUSES", "%d" % dia, Rect2(28, 140, 240, 36), Rect2(280, 140, 200, 38), 17, 19, GamePalette.COLOR_HUD_ACCENT, GamePalette.COLOR_HUD_ACCENT)

	_menu = OverlayMenu.new()
	_menu.add_entry("(%s) PLAY AGAIN" % UIKit.action_primary_key_name("action_kick"), func(): _restart(), GamePalette.COLOR_HUD_GREEN, card, Vector2(110, 536), Vector2(460, 60), 23)
	_menu.add_entry("(ESC) QUIT TO MAIN", func(): _to_title(), GamePalette.COLOR_HUD_ACCENT, card, Vector2(110, 614), Vector2(460, 56), 21, true, [KEY_Q, KEY_ESCAPE], HORIZONTAL_ALIGNMENT_CENTER, -1, false)
	_menu.build_buttons(_audio_port())
	grab_first_focus(card)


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
	# The kick action (whatever key/button it is bound to) plays again,
	# replacing R/Enter/ui_accept. Works for keyboard and gamepad alike.
	if event.is_action_pressed("action_kick"):
		_restart()
		_consume_input_event()
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if _menu != null and _menu.handle_key_event(ke):
			_consume_input_event()
