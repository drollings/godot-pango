extends GameOverlay

signal resume_game
signal restart_game
signal back_to_title

var _title_label: Label
var _status_label: Label
var _content: Control
var _emitted: bool = false
var settings_controller: SettingsController = null


func signal_bindings() -> Array[OverlayBinding]:
	return [
		OverlayBinding.new(&"resume_game", OverlayBinding.Action.RESUME_GAME),
		OverlayBinding.new(&"restart_game", OverlayBinding.Action.RESTART_GAME),
		OverlayBinding.new(&"back_to_title", OverlayBinding.Action.BACK_TO_TITLE),
	]


func _get_settings() -> SettingsController:
	if settings_controller == null:
		settings_controller = SettingsController.new(_get_services())
		settings_controller.persistence_changed.connect(_on_persistence_changed)
	return settings_controller


func _on_persistence_changed(ok: bool, _section: StringName) -> void:
	if _status_label == null:
		return
	_status_label.text = ("" if ok else "Setting applied; save failed (config protected or unwritable)")


func _play_click() -> void:
	_get_services().play_sfx_named("UI_SELECT")


func _ready() -> void:
	layer = 20
	_build()


func _build() -> void:
	var card := UIKit.make_overlay_shell(self, Rect2(340, 192, 600, 576), GamePalette.COLOR_HUD_GOLD, Color(0.05, 0.032, 0.018, 0.97), Color(0.03, 0.018, 0.005, 0.68), 14)

	_title_label = UIKit.make_label("PAUSED", Vector2(40, 26), 58, GamePalette.COLOR_HUD_TEXT, HORIZONTAL_ALIGNMENT_CENTER, 520, 6, 74)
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
	_status_label = UIKit.make_label("", Vector2(40, 522), 15, GamePalette.COLOR_HUD_GOLD, HORIZONTAL_ALIGNMENT_CENTER, 520, 2, 28)
	card.add_child(_status_label)
	_rebuild_buttons()


func _rebuild_buttons() -> void:
	for c in _content.get_children():
		_content.remove_child(c)
		c.queue_free()

	var svc := _get_services()
	var score := svc.get_score()
	_content.add_child(UIKit.make_label("SCORE  %06d" % score, Vector2(40, 0), 24, GamePalette.COLOR_HUD_GOLD, HORIZONTAL_ALIGNMENT_CENTER, 520, 3, 36))

	_add_btn("(P) RESUME", 58, func(): _emit_and_free(resume_game), GamePalette.COLOR_HUD_GREEN)
	_add_btn("(R) RESTART", 130, func(): _emit_and_free(restart_game), GamePalette.COLOR_HUD_TEXT)

	var sfx_pct := int(roundf(svc.get_sound_fx_volume() * 100.0))
	var mus_pct := int(roundf(svc.get_music_volume() * 100.0))
	_add_btn("(S) SFX VOLUME: %d%%" % sfx_pct, 202, _toggle_sfx, GamePalette.COLOR_HUD_ACCENT)
	_add_btn("(M) MUSIC VOLUME: %d%%" % mus_pct, 274, _toggle_music, GamePalette.COLOR_HUD_ACCENT)

	_add_btn("(ESC) QUIT TO MAIN", 362, func(): _emit_and_free(back_to_title), GamePalette.COLOR_HUD_RED)
	grab_first_focus(_content)


func _add_btn(txt: String, y: float, cb: Callable, accent: Color) -> void:
	var audio_port: AudioPort = audio if audio != null else LegacyGameServicesPorts.audio_bridge(_get_services())
	var b := UIKit.make_button_with_audio(txt, Rect2(110, y, 380, 56), 21, accent, cb, audio_port, true)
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
