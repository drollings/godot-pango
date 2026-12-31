extends CanvasLayer

signal resume_game
signal restart_game
signal back_to_title

var _title_label: Label
var _content: Control
var _emitted: bool = false
var services: GameServices = null
var settings: SettingsController = null

func configure_services(p_services: GameServices) -> void:
	services = p_services
	settings = null

func _get_services() -> GameServices:
	if services == null:
		services = GameServices.from_tree()
	return services

func _get_settings() -> SettingsController:
	if settings == null:
		settings = SettingsController.new(_get_services())
	return settings

func _play_click() -> void:
	_get_services().play_sfx_named("UI_SELECT")

func _ready() -> void:
	layer = 20
	_build()

func _build() -> void:
	var card := UIKit.make_overlay_shell(self, Rect2(340, 192, 600, 576), GameConfig.COLOR_HUD_GOLD, Color(0.05, 0.032, 0.018, 0.97), Color(0.03, 0.018, 0.005, 0.68), 14)

	_title_label = UIKit.make_label("PAUSED", Vector2(40, 26), 58, GameConfig.COLOR_HUD_TEXT, HORIZONTAL_ALIGNMENT_CENTER, 520, 6, 74)
	card.add_child(_title_label)
	var p_tr := UIKit.make_icon_rect("pango_icon", Vector2(68, 68), Vector2(30, 30), true)
	card.add_child(p_tr)
	var b_tr := UIKit.make_icon_rect("bee_icon", Vector2(68, 68), Vector2(502, 30), true)
	card.add_child(b_tr)

	_content = Control.new()
	_content.position = Vector2(0, 116)
	_content.size = Vector2(600, 490)
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(_content)
	_rebuild_buttons()

func _rebuild_buttons() -> void:
	for c in _content.get_children():
		_content.remove_child(c)
		c.queue_free()

	var svc := _get_services()
	var score := svc.get_score()
	_content.add_child(UIKit.make_label("SCORE  %06d" % score, Vector2(40, 0), 24, GameConfig.COLOR_HUD_GOLD, HORIZONTAL_ALIGNMENT_CENTER, 520, 3, 36))

	_add_btn("(P) RESUME", 58, func(): _emit_and_free(resume_game), GameConfig.COLOR_HUD_GREEN)
	_add_btn("(R) RESTART", 130, func(): _emit_and_free(restart_game), GameConfig.COLOR_HUD_TEXT)

	var sfx_pct := int(roundf(svc.get_sound_fx_volume() * 100.0))
	var mus_pct := int(roundf(svc.get_music_volume() * 100.0))
	_add_btn("(S) SFX VOLUME: %d%%" % sfx_pct, 202, _toggle_sfx, GameConfig.COLOR_HUD_ACCENT)
	_add_btn("(M) MUSIC VOLUME: %d%%" % mus_pct, 274, _toggle_music, GameConfig.COLOR_HUD_ACCENT)

	_add_btn("(ESC) QUIT TO MAIN", 362, func(): _emit_and_free(back_to_title), GameConfig.COLOR_HUD_RED)

func _add_btn(txt: String, y: float, cb: Callable, accent: Color) -> void:
	var b := UIKit.make_button(txt, Rect2(110, y, 380, 56), 21, accent, cb, _get_services())
	_content.add_child(b)

func _emit_and_free(sig: Signal) -> void:
	# Emit synchronously — Main transitions FSM and manages overlay lifetime.
	if _emitted:
		return
	_emitted = true
	sig.emit()

func _toggle_sfx() -> void:
	if _get_services().is_game_manager_available():
		_get_settings().cycle_sfx_volume()
	_rebuild_buttons()

func _toggle_music() -> void:
	if _get_services().is_game_manager_available():
		_get_settings().cycle_music_volume()
	_rebuild_buttons()

func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if not ke.pressed or ke.is_echo():
		return
	# NOTE: P/Esc resume is handled solely by Main (pause action toggle).
	# Handling KEY_P here too double-toggles within one press (see main.gd).
	match ke.keycode:
		KEY_R:
			_emit_and_free(restart_game)
		KEY_ESCAPE:
			_emit_and_free(back_to_title)
		KEY_S:
			_play_click()
			_toggle_sfx()
		KEY_M:
			_play_click()
			_toggle_music()
		_:
			return
	_consume_input_event()

func _consume_input_event() -> void:
	UIKit.consume_input_event(self)
