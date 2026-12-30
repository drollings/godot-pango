extends CanvasLayer

## Arcade title screen with Start, Configure (volumes, stun rule, window mode),
## and Key Layouts rebinding — mirrors reference project's title screen flow.

signal start_game
signal back_to_menu

enum Mode { MAIN, CONFIGURE, KEYS }

var current_mode: int = Mode.MAIN
var waiting_for_key: bool = false
var selected_action: String = ""
var key_actions: Array[String] = ["move_up", "move_down", "move_left", "move_right", "action_peck"]

var _card: Panel
var _title_label: Label
var _subtitle_label: Label
var _content: Control
var _status_label: Label

func _ready() -> void:
	layer = 20
	_build_shell()
	_rebuild_content()

func _build_shell() -> void:
	var root_c := Control.new()
	root_c.name = "OverlayRoot"
	root_c.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_c.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root_c)

	var dim := ColorRect.new()
	dim.position = Vector2.ZERO
	dim.size = GameConfig.DESIGN_SIZE
	dim.color = Color(0.03, 0.02, 0.008, 0.62)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_c.add_child(dim)

	_card = UIKit.make_panel(Rect2(200, 78, 880, 806), GameConfig.COLOR_BORDER_GREEN, Color(0.048, 0.032, 0.018, 0.96), 16)
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_c.add_child(_card)

	# Header accent bar
	var header_strip := ColorRect.new()
	header_strip.position = Vector2(3, 3)
	header_strip.size = Vector2(_card.size.x - 6, 116)
	header_strip.color = Color(0.08, 0.12, 0.035, 0.8)
	header_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(header_strip)

	var pango_tr := UIKit.make_icon_rect("pango_icon", Vector2(96, 96), Vector2(40, 14), true)
	_card.add_child(pango_tr)
	var bee_tr := UIKit.make_icon_rect("bee_icon", Vector2(96, 96), Vector2(_card.size.x - 136, 14), true)
	_card.add_child(bee_tr)

	_title_label = UIKit.make_label("PANGO", Vector2(150, 16), 72, GameConfig.COLOR_HUD_TEXT, HORIZONTAL_ALIGNMENT_CENTER, _card.size.x - 300.0, 8, 78)
	_card.add_child(_title_label)
	_subtitle_label = UIKit.make_label("BLOCK MAZE ARCADE", Vector2(150, 96), 20, GameConfig.COLOR_HUD_ACCENT, HORIZONTAL_ALIGNMENT_CENTER, _card.size.x - 300.0, 2, 30)
	_card.add_child(_subtitle_label)

	_content = Control.new()
	_content.position = Vector2(0, 132)
	_content.size = Vector2(_card.size.x, _card.size.y - 132)
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(_content)

func _clear_content() -> void:
	for c in _content.get_children():
		_content.remove_child(c)
		c.queue_free()
	_status_label = null

func _show_status(text: String) -> void:
	if _status_label == null:
		_status_label = UIKit.make_label(text, Vector2(40, _content.size.y - 34), 15, GameConfig.COLOR_HUD_GOLD, HORIZONTAL_ALIGNMENT_CENTER, _content.size.x - 80.0, 2, 28)
		_content.add_child(_status_label)
	else:
		_status_label.text = text

func _rebuild_content() -> void:
	_clear_content()
	if _subtitle_label != null:
		_subtitle_label.visible = (current_mode == Mode.MAIN)
	if _title_label != null:
		_title_label.add_theme_font_size_override("font_size", 72 if current_mode == Mode.MAIN else 60)
		_title_label.position.y = 18 if current_mode == Mode.MAIN else 24
	match current_mode:
		Mode.MAIN:
			_title_label.text = "PANGO"
			_build_main_menu()
		Mode.CONFIGURE:
			_title_label.text = "CONFIGURE"
			_build_configure_menu()
		Mode.KEYS:
			_title_label.text = "KEY LAYOUTS"
			_build_keys_menu()

func _show_main() -> void:
	waiting_for_key = false
	current_mode = Mode.MAIN
	_rebuild_content()

func _build_main_menu() -> void:
	var gm = GameConfig.gm()
	var hs := int(gm.get("high_score")) if gm != null else 0
	_content.add_child(UIKit.make_label("HIGH SCORE  %06d" % hs, Vector2(80, 4), 24, GameConfig.COLOR_HUD_GOLD, HORIZONTAL_ALIGNMENT_CENTER, 720, 3, 36))

	# How-to-play strip
	_content.add_child(UIKit.make_wrapped_label(
		"Peck blocks down maze lanes with SPACE to squash bees. Kick the WALL itself (or a block backed against it) to shake the wall and stun every bee next to a wall — then walk over them! Diamonds: peck them flying (never push) and align all 3 for bonus.",
		Vector2(74, 48), Vector2(732, 84), 16, GameConfig.COLOR_HUD_CREAM))

	# Illustrative mini row: block -> Sno-Bee
	var bx := 130.0
	for i in range(3):
		var tr := UIKit.make_icon_rect("block", Vector2(48, 48), Vector2(bx + i * 54, 146), true)
		_content.add_child(tr)
	var arrow_lbl := UIKit.make_label(">>>", Vector2(bx + 172, 150), 26, GameConfig.COLOR_HUD_GOLD, HORIZONTAL_ALIGNMENT_CENTER, 90, 2, 40)
	_content.add_child(arrow_lbl)
	var foe_tr := UIKit.make_icon_rect("bee_icon", Vector2(48, 48), Vector2(bx + 276, 146), true)
	_content.add_child(foe_tr)
	var gem_tr := UIKit.make_icon_rect("diamond_gem", Vector2(48, 48), Vector2(_content.size.x - bx - 48, 146), true)
	_content.add_child(gem_tr)

	# Menu buttons
	_add_button("(S) START GAME", Vector2(220, 230), _do_start, GameConfig.COLOR_HUD_GREEN, 26)

	_add_button("(C) CONFIGURE", Vector2(220, 308), func(): current_mode = Mode.CONFIGURE; _rebuild_content(), GameConfig.COLOR_HUD_ACCENT, 22)
	_add_button("(K) KEY LAYOUTS", Vector2(220, 380), func(): current_mode = Mode.KEYS; _rebuild_content(), GameConfig.COLOR_HUD_ACCENT, 22)

	var wname := "Windowed"
	var gfx = GameConfig.gfx()
	if gfx != null:
		wname = gfx.call("get_window_mode_name")
	_add_button("(W) WINDOW: " + wname.to_upper(), Vector2(220, 452), _cycle_window_mode, GameConfig.COLOR_HUD_TEXT, 21)

	_add_button("(ESC) QUIT", Vector2(220, 550), _quit_game, GameConfig.COLOR_HUD_RED, 22)

func _add_button(label_text: String, pos_in_content: Vector2, action: Callable, accent: Color, fsize: int) -> Button:
	var b := UIKit.make_button(label_text, Rect2(220, pos_in_content.y, 440, 56), fsize, accent, func():
		GameConfig.play_sfx_named("UI_SELECT")
		action.call()
	)
	# Center horizontally inside content.
	b.position.x = (_content.size.x - b.size.x) * 0.5
	_content.add_child(b)
	return b

func _build_configure_menu() -> void:
	var gm = GameConfig.gm()
	_title_label.text = "CONFIGURE"
	_content.add_child(UIKit.make_label("AUDIO & GAMEPLAY OPTIONS", Vector2(60, 10), 22, GameConfig.COLOR_HUD_ACCENT, HORIZONTAL_ALIGNMENT_CENTER, _content.size.x - 120.0, 3, 36))

	var sfx_v := float(gm.get("sound_fx_volume")) if gm != null else 0.8
	var mus_v := float(gm.get("music_volume")) if gm != null else 0.35
	var stun_on := bool(gm.get("stun_enabled_global")) if gm != null else true

	_add_button("SFX VOLUME: %d%%   (S)" % int(roundf(sfx_v * 100.0)), Vector2(220, 78), _cycle_sfx_volume, GameConfig.COLOR_HUD_TEXT, 21)
	_add_button("MUSIC VOLUME: %d%%   (M)" % int(roundf(mus_v * 100.0)), Vector2(220, 152), _cycle_music_volume, GameConfig.COLOR_HUD_TEXT, 21)
	_add_button("SHATTER STUN: %s   (V)" % ("ON" if stun_on else "OFF"), Vector2(220, 226), _toggle_stun_rule, GameConfig.COLOR_HUD_GREEN, 21)

	var wname := "Windowed"
	var gfx = GameConfig.gfx()
	if gfx != null:
		wname = gfx.call("get_window_mode_name")
	_add_button("WINDOW: " + wname.to_upper() + "   (W)", Vector2(220, 300), _cycle_window_mode, GameConfig.COLOR_HUD_ACCENT, 21)

	_add_button("BACK TO TITLE   (Q / ESC)", Vector2(220, 408), _show_main, GameConfig.COLOR_HUD_GOLD, 21)
	_content.add_child(UIKit.make_label("SETTINGS SAVE AUTOMATICALLY TO user://save.cfg", Vector2(40, 500), 14, GameConfig.COLOR_HUD_DIM, HORIZONTAL_ALIGNMENT_CENTER, _content.size.x - 80.0, 2, 28))

func _build_keys_menu() -> void:
	_title_label.text = "KEY LAYOUTS"
	var labels_map := {
		"move_up": "Move Up",
		"move_down": "Move Down",
		"move_left": "Move Left",
		"move_right": "Move Right",
		"action_peck": "Peck Block",
	}
	_content.add_child(UIKit.make_label("PRESS 1-5 TO REBIND AN ACTION", Vector2(60, 6), 20, GameConfig.COLOR_HUD_ACCENT, HORIZONTAL_ALIGNMENT_CENTER, _content.size.x - 120.0, 3, 34))

	for i in range(key_actions.size()):
		var action_name: String = key_actions[i]
		var key_name := _primary_key_name(action_name)
		var idx := i + 1
		var row_y := 54.0 + float(i) * 68.0
		var btn := UIKit.make_button("(%d) %-16s :  %s" % [idx, labels_map[action_name], key_name], Rect2(170, row_y, 540, 52), 20, GameConfig.COLOR_HUD_TEXT, func():
			GameConfig.play_sfx_named("UI_SELECT")
			_begin_rebind(action_name)
		)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		for st_name in ["normal", "hover", "pressed", "focus"]:
			var sb: StyleBoxFlat = btn.get_theme_stylebox(st_name).duplicate() as StyleBoxFlat
			if sb != null:
				sb.content_margin_left = 28
				btn.add_theme_stylebox_override(st_name, sb)
		btn.position.x = (_content.size.x - btn.size.x) * 0.5
		_content.add_child(btn)

	_add_button("(R) RESET DEFAULTS", Vector2(220, 412), _reset_keys, GameConfig.COLOR_HUD_ACCENT, 19)
	_add_button("(Q) SAVE & BACK", Vector2(220, 478), func(): _save_and_back(), GameConfig.COLOR_HUD_GREEN, 19)
	_show_status("Click a row or press 1-5, then press the new key. ESC cancels.")
	# Show OS-appropriate config file location (e.g. ~/.config/godot-pango/config.json on Linux).
	var gm_script := load("res://scripts/game_manager.gd") as GDScript
	var p := str(gm_script.call("get_keybindings_config_path"))
	var home := OS.get_environment("HOME")
	if home != "" and p.begins_with(home):
		p = "~" + p.substr(home.length())
	_content.add_child(UIKit.make_label("Config: " + p, Vector2(40, 534), 14, GameConfig.COLOR_HUD_ACCENT, HORIZONTAL_ALIGNMENT_CENTER, _content.size.x - 80.0, 2, 28))

func _primary_key_name(action_name: String) -> String:
	var evts := InputMap.action_get_events(action_name)
	for e in evts:
		if e is InputEventKey:
			return _key_display(e as InputEventKey)
	return "?"

func _key_display(e: InputEventKey) -> String:
	var code := e.physical_keycode if e.physical_keycode != 0 else e.keycode
	return OS.get_keycode_string(code)

func _begin_rebind(action_name: String) -> void:
	selected_action = action_name
	waiting_for_key = true
	_show_status("Press a key for %s ... (ESC to cancel)" % action_name.to_upper())

func _reset_keys() -> void:
	waiting_for_key = false
	var gm = GameConfig.gm()
	if gm != null:
		gm.call("reset_keybindings_to_default")
	_rebuild_content()

func _save_and_back() -> void:
	waiting_for_key = false
	var gm = GameConfig.gm()
	if gm != null:
		gm.call("save_keybindings")
	_title_label.text = "PANGO"
	_show_main()

# ---------------------------------------------------------------------------
# Actions
# ---------------------------------------------------------------------------

func _do_start() -> void:
	GameConfig.play_sfx_named("UI_SELECT")
	emit_signal("start_game")

func _cycle_sfx_volume() -> void:
	var gm = GameConfig.gm()
	if gm == null:
		return
	var steps := [0.0, 0.2, 0.4, 0.6, 0.8, 1.0]
	var cur := float(gm.get("sound_fx_volume"))
	var best_i := 0
	var best_d := 999.0
	for i in range(steps.size()):
		var d := absf(steps[i] - cur)
		if d < best_d:
			best_d = d
			best_i = i
	var nv: float = steps[(best_i + 1) % steps.size()]
	var sm = GameConfig.sound()
	if sm != null:
		sm.call("set_sfx_volume", nv)
	gm.set("sound_fx_volume", nv)
	gm.call("save_game")
	GameConfig.play_sfx_named("UI_SELECT")
	if current_mode == Mode.CONFIGURE:
		_rebuild_content()

func _cycle_music_volume() -> void:
	var gm = GameConfig.gm()
	if gm == null:
		return
	var steps := [0.0, 0.2, 0.35, 0.55, 0.8, 1.0]
	var cur := float(gm.get("music_volume"))
	var best_i := 0
	var best_d := 999.0
	for i in range(steps.size()):
		var d := absf(steps[i] - cur)
		if d < best_d:
			best_d = d
			best_i = i
	var nv: float = steps[(best_i + 1) % steps.size()]
	var sm = GameConfig.sound()
	if sm != null:
		sm.call("set_music_volume", nv)
	gm.set("music_volume", nv)
	gm.call("save_game")
	if current_mode == Mode.CONFIGURE:
		_rebuild_content()

func _toggle_stun_rule() -> void:
	var gm = GameConfig.gm()
	if gm != null:
		gm.set("stun_enabled_global", not bool(gm.get("stun_enabled_global")))
		gm.call("save_game")
	GameConfig.play_sfx_named("UI_SELECT")
	if current_mode == Mode.CONFIGURE:
		_rebuild_content()

func _cycle_window_mode() -> void:
	var gfx = GameConfig.gfx()
	if gfx != null:
		gfx.call("cycle_window_mode")
	GameConfig.play_sfx_named("UI_SELECT")
	_rebuild_content()

func _quit_game() -> void:
	var tree := get_tree()
	if tree != null:
		tree.quit()

# ---------------------------------------------------------------------------
# Keyboard handling (mirrors reference TitleScreen _input pattern)
# ---------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if not ke.pressed or ke.is_echo():
		return

	if waiting_for_key:
		if ke.keycode == KEY_ESCAPE:
			waiting_for_key = false
			_rebuild_content()
		elif ke.keycode == KEY_ENTER:
			_save_and_back()
		else:
			_assign_key(ke)
		_consume_input_event()
		return

	match current_mode:
		Mode.MAIN:
			_handle_main_input(ke)
		Mode.CONFIGURE:
			_handle_configure_input(ke)
		Mode.KEYS:
			_handle_keys_input(ke)

func _handle_main_input(ke: InputEventKey) -> void:
	match ke.keycode:
		KEY_S, KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			_do_start()
			_consume_input_event()
		KEY_C:
			current_mode = Mode.CONFIGURE
			_rebuild_content()
			_consume_input_event()
		KEY_K:
			current_mode = Mode.KEYS
			_rebuild_content()
			_consume_input_event()
		KEY_W:
			_cycle_window_mode()
			_consume_input_event()
		KEY_ESCAPE:
			_quit_game()
			_consume_input_event()

func _handle_configure_input(ke: InputEventKey) -> void:
	match ke.keycode:
		KEY_Q, KEY_ESCAPE:
			_title_label.text = "PANGO"
			_show_main()
			_consume_input_event()
		KEY_S:
			_cycle_sfx_volume()
			_consume_input_event()
		KEY_M:
			_cycle_music_volume()
			_consume_input_event()
		KEY_V:
			_toggle_stun_rule()
			_consume_input_event()
		KEY_W:
			_cycle_window_mode()
			_consume_input_event()

func _handle_keys_input(ke: InputEventKey) -> void:
	match ke.keycode:
		KEY_Q, KEY_ESCAPE:
			_title_label.text = "PANGO"
			_show_main()
			_consume_input_event()
		KEY_ENTER, KEY_KP_ENTER:
			_save_and_back()
			_consume_input_event()
		KEY_R:
			_reset_keys()
			_consume_input_event()
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5:
			var idx := ke.keycode - KEY_1
			if idx >= 0 and idx < key_actions.size():
				_begin_rebind(key_actions[idx])
			_consume_input_event()

func _assign_key(ke: InputEventKey) -> void:
	if selected_action == "" or not InputMap.has_action(selected_action):
		return
	var gm = GameConfig.gm()
	if gm != null:
		gm.call("rebind_action_key", selected_action, ke)
	else:
		InputMap.action_erase_events(selected_action)
		InputMap.action_add_event(selected_action, ke)
	waiting_for_key = false
	selected_action = ""
	_rebuild_content()
	_show_status("Key updated! Press ENTER or click Save & Back to persist.")

func _consume_input_event() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()
