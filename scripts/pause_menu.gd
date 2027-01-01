extends GameOverlay

signal resume_game
signal restart_game
signal back_to_title

var _title_label: Label
var _status_label: Label
var _content: Control
var _emitted: bool = false
var _menu: OverlayMenu = null


func signal_bindings() -> Array[OverlayBinding]:
	return [
		OverlayBinding.new(&"resume_game", OverlayBinding.Action.RESUME_GAME),
		OverlayBinding.new(&"restart_game", OverlayBinding.Action.RESTART_GAME),
		OverlayBinding.new(&"back_to_title", OverlayBinding.Action.BACK_TO_TITLE),
	]


func _on_persistence_changed(ok: bool, _section: StringName) -> void:
	if _status_label == null:
		return
	_status_label.text = ("" if ok else "Setting applied; save failed (config protected or unwritable)")


func _ready() -> void:
	layer = 20
	_build()


func _build() -> void:
	var card := UIKit.make_overlay_shell(self, Rect2(340, 192, 600, 576), GamePalette.COLOR_HUD_GOLD, GamePalette.COLOR_UI_PAUSE_BG, GamePalette.COLOR_UI_PAUSE_DIM, 14)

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

	var run_port := _run_port()
	var score := run_port.get_score() if run_port != null else 0
	_content.add_child(UIKit.make_label("SCORE  %06d" % score, Vector2(40, 0), 24, GamePalette.COLOR_HUD_GOLD, HORIZONTAL_ALIGNMENT_CENTER, 520, 3, 36))

	_menu = OverlayMenu.new()
	_menu.add_entry("(P) RESUME", func(): _emit_and_free(resume_game), GamePalette.COLOR_HUD_GREEN, _content, Vector2(110, 58), Vector2(380, 56), 21)
	_menu.add_entry("(R) RESTART", func(): _emit_and_free(restart_game), GamePalette.COLOR_HUD_TEXT, _content, Vector2(110, 130), Vector2(380, 56), 21, true, [KEY_R], HORIZONTAL_ALIGNMENT_CENTER, -1, false)

	var settings_port := _settings_port()
	var sfx_v := settings_port.get_sound_fx_volume() if settings_port != null else GameTuning.DEFAULT_SFX_VOLUME
	var mus_v := settings_port.get_music_volume() if settings_port != null else GameTuning.DEFAULT_MUSIC_VOLUME
	var sfx_pct := int(roundf(sfx_v * 100.0))
	var mus_pct := int(roundf(mus_v * 100.0))
	_menu.add_entry("(S) SFX VOLUME: %d%%" % sfx_pct, _toggle_sfx, GamePalette.COLOR_HUD_ACCENT, _content, Vector2(110, 202), Vector2(380, 56), 21, true, [KEY_S])
	_menu.add_entry("(M) MUSIC VOLUME: %d%%" % mus_pct, _toggle_music, GamePalette.COLOR_HUD_ACCENT, _content, Vector2(110, 274), Vector2(380, 56), 21, true, [KEY_M])
	_menu.add_entry("(ESC) QUIT TO MAIN", func(): _emit_and_free(back_to_title), GamePalette.COLOR_HUD_RED, _content, Vector2(110, 362), Vector2(380, 56), 21, true, [KEY_ESCAPE], HORIZONTAL_ALIGNMENT_CENTER, -1, false)
	_menu.build_buttons(_audio_port())
	grab_first_focus(_content)


func _emit_and_free(sig: Signal) -> void:
	# Emit synchronously — Main transitions FSM and manages overlay lifetime.
	if _emitted:
		return
	_emitted = true
	sig.emit()


func _run_available() -> bool:
	var run_port := _run_port()
	return run_port != null and run_port.has_run_state()


func _toggle_sfx() -> void:
	if _run_available():
		_get_settings().cycle_sfx_volume()
	_rebuild_buttons()


func _toggle_music() -> void:
	if _run_available():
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
	if _menu != null and _menu.handle_key_event(ke):
		_consume_input_event()


