extends CanvasLayer

signal resume_game
signal restart_game
signal back_to_title

var _title_label: Label
var _content: Control
var _emitted: bool = false

func _ready() -> void:
	layer = 20
	_build()

func _build() -> void:
	var root_c := Control.new()
	root_c.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_c.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root_c)

	var dim := ColorRect.new()
	dim.size = GameConfig.DESIGN_SIZE
	dim.color = Color(0.03, 0.018, 0.005, 0.68)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_c.add_child(dim)

	var card := UIKit.make_panel(Rect2(340, 192, 600, 576), GameConfig.COLOR_HUD_GOLD, Color(0.05, 0.032, 0.018, 0.97), 14)
	root_c.add_child(card)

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

	var gm = GameConfig.gm()
	var score := int(gm.get("score")) if gm != null else 0
	_content.add_child(UIKit.make_label("SCORE  %06d" % score, Vector2(40, 0), 24, GameConfig.COLOR_HUD_GOLD, HORIZONTAL_ALIGNMENT_CENTER, 520, 3, 36))

	_add_btn("RESUME   (P / ESC)", 58, func(): _emit_and_free(resume_game), GameConfig.COLOR_HUD_GREEN)
	_add_btn("RESTART RUN   (R)", 130, func(): _emit_and_free(restart_game), GameConfig.COLOR_HUD_TEXT)

	var sfx_pct := int(roundf(float(gm.get("sound_fx_volume")) * 100.0)) if gm != null else 80
	var mus_pct := int(roundf(float(gm.get("music_volume")) * 100.0)) if gm != null else 35
	_add_btn("SFX VOLUME: %d%%   (S)" % sfx_pct, 202, _toggle_sfx, GameConfig.COLOR_HUD_ACCENT)
	_add_btn("MUSIC VOLUME: %d%%   (M)" % mus_pct, 274, _toggle_music, GameConfig.COLOR_HUD_ACCENT)

	_add_btn("RETURN TO TITLE   (T)", 362, func(): _emit_and_free(back_to_title), GameConfig.COLOR_HUD_RED)

func _add_btn(txt: String, y: float, cb: Callable, accent: Color) -> void:
	var b := UIKit.make_button(txt, Rect2(110, y, 380, 56), 21, accent, func():
		GameConfig.play_sfx_named("UI_SELECT")
		cb.call()
	)
	_content.add_child(b)

func _emit_and_free(sig: Signal) -> void:
	# Emit synchronously — Main transitions FSM and manages overlay lifetime.
	if _emitted:
		return
	_emitted = true
	sig.emit()

func _toggle_sfx() -> void:
	var gm = GameConfig.gm()
	if gm != null:
		var cur := float(gm.get("sound_fx_volume"))
		var nv := 0.0 if cur > 0.8 else (cur + 0.2)
		gm.set("sound_fx_volume", nv)
		var sm = GameConfig.sound()
		if sm != null:
			sm.call("set_sfx_volume", nv)
		GameConfig.play_sfx_named("UI_SELECT")
		gm.call("save_game")
	_rebuild_buttons()

func _toggle_music() -> void:
	var gm = GameConfig.gm()
	if gm != null:
		var cur := float(gm.get("music_volume"))
		var nv := 0.0 if cur > 0.8 else (cur + 0.2)
		gm.set("music_volume", nv)
		var sm = GameConfig.sound()
		if sm != null:
			sm.call("set_music_volume", nv)
		GameConfig.play_sfx_named("UI_SELECT")
		gm.call("save_game")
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
		KEY_T:
			_emit_and_free(back_to_title)
		KEY_S:
			_toggle_sfx()
		KEY_M:
			_toggle_music()
		_:
			return
	_consume_input_event()

func _consume_input_event() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()
