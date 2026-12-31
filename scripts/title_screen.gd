extends GameOverlay

## Arcade title screen with Start, Configure (volumes, stun rule, window mode),
## and Key Layouts rebinding — mirrors reference project's title screen flow.

signal start_game

enum Mode { MAIN, CONFIGURE, KEYS }

var current_mode: int = Mode.MAIN
var waiting_for_key: bool = false


func is_waiting_for_key() -> bool:
	return waiting_for_key


var selected_action: String = ""
var settings_controller: SettingsController = null

var _card: Panel
var _title_label: Label
var _subtitle_label: Label
var _content: Control
var _status_label: Label


func configure_services(p_services: GameServices) -> void:
	super.configure_services(p_services)
	settings_controller = null


func signal_bindings() -> Array[OverlayBinding]:
	return [OverlayBinding.new(&"start_game", OverlayBinding.Action.START_GAME)]


func _get_settings() -> SettingsController:
	if settings_controller == null:
		settings_controller = SettingsController.new(_get_services())
		settings_controller.persistence_changed.connect(_on_persistence_changed)
	return settings_controller


func _on_persistence_changed(ok: bool, _section: StringName) -> void:
	if not ok:
		_show_status("Setting applied; save failed (config protected or unwritable)")


func _play_click() -> void:
	_get_services().play_sfx_named("UI_SELECT")


func _ready() -> void:
	layer = 20
	_build_shell()
	_rebuild_content()


func _build_shell() -> void:
	_card = UIKit.make_overlay_shell(self, Rect2(200, 78, 880, 806), GamePalette.COLOR_BORDER_GREEN, Color(0.048, 0.032, 0.018, 0.96), Color(0.03, 0.02, 0.008, 0.62), 16, "OverlayRoot")
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE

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

	_title_label = UIKit.make_label("PANGO", Vector2(150, 16), 72, GamePalette.COLOR_HUD_TEXT, HORIZONTAL_ALIGNMENT_CENTER, _card.size.x - 300.0, 8, 78)
	_card.add_child(_title_label)
	_subtitle_label = UIKit.make_label("BLOCK MAZE ARCADE", Vector2(150, 96), 20, GamePalette.COLOR_HUD_ACCENT, HORIZONTAL_ALIGNMENT_CENTER, _card.size.x - 300.0, 2, 30)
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
		_status_label = UIKit.make_label(text, Vector2(40, _content.size.y - 34), 15, GamePalette.COLOR_HUD_GOLD, HORIZONTAL_ALIGNMENT_CENTER, _content.size.x - 80.0, 2, 28)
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
	grab_first_focus(_content)


func _show_main() -> void:
	waiting_for_key = false
	current_mode = Mode.MAIN
	_rebuild_content()


func _build_main_menu() -> void:
	var hs := _get_services().get_high_score()
	_content.add_child(UIKit.make_label("HIGH SCORE  %06d" % hs, Vector2(80, 4), 24, GamePalette.COLOR_HUD_GOLD, HORIZONTAL_ALIGNMENT_CENTER, 720, 3, 36))

	# How-to-play strip
	var peck_key := UIKit.action_primary_key_name("action_peck").to_upper()
	_content.add_child(UIKit.make_wrapped_label("Peck blocks down maze lanes with %s to squash bees. Kick the WALL itself (or a block backed against it) to shake that wall section and stun every bee next to it — then walk over them! Diamonds: peck them flying (never push) and align all 3 for bonus." % peck_key, Vector2(74, 48), Vector2(732, 84), 16, GamePalette.COLOR_HUD_CREAM))

	# Illustrative mini row: block -> Sno-Bee
	var bx := 130.0
	for i in range(3):
		var block_icon_rect := UIKit.make_icon_rect("block", Vector2(48, 48), Vector2(bx + i * 54, 146), true)
		_content.add_child(block_icon_rect)
	var arrow_lbl := UIKit.make_label(">>>", Vector2(bx + 172, 150), 26, GamePalette.COLOR_HUD_GOLD, HORIZONTAL_ALIGNMENT_CENTER, 90, 2, 40)
	_content.add_child(arrow_lbl)
	var foe_tr := UIKit.make_icon_rect("bee_icon", Vector2(48, 48), Vector2(bx + 276, 146), true)
	_content.add_child(foe_tr)
	var gem_tr := UIKit.make_icon_rect("diamond_gem", Vector2(48, 48), Vector2(_content.size.x - bx - 48, 146), true)
	_content.add_child(gem_tr)

	# Menu buttons
	_add_button("(%s) START GAME" % UIKit.action_primary_key_name("action_peck"), Vector2(220, 230), _do_start, GamePalette.COLOR_HUD_GREEN, 26)

	_add_button(
		"(1) CONFIGURE",
		Vector2(220, 308),
		func():
			current_mode = Mode.CONFIGURE
			_rebuild_content(),
		GamePalette.COLOR_HUD_ACCENT,
		22
	)
	_add_button(
		"(2) KEY LAYOUTS",
		Vector2(220, 380),
		func():
			current_mode = Mode.KEYS
			_rebuild_content(),
		GamePalette.COLOR_HUD_ACCENT,
		22
	)

	var wname := _get_services().get_window_mode_name()
	_add_button("(3) WINDOW: " + wname.to_upper(), Vector2(220, 452), _cycle_window_mode, GamePalette.COLOR_HUD_TEXT, 21)

	_add_button("(ESC) QUIT", Vector2(220, 550), _quit_game, GamePalette.COLOR_HUD_RED, 22)


func _add_button(label_text: String, pos_in_content: Vector2, action: Callable, accent: Color, fsize: int) -> Button:
	var audio_port: AudioPort = audio if audio != null else LegacyGameServicesPorts.audio_bridge(_get_services())
	var b := UIKit.make_button_with_audio(label_text, Rect2(pos_in_content.x, pos_in_content.y, 440, 56), fsize, accent, action, audio_port, true)
	_content.add_child(b)
	return b


func _build_configure_menu() -> void:
	_title_label.text = "CONFIGURE"
	_content.add_child(UIKit.make_label("AUDIO & GAMEPLAY OPTIONS", Vector2(60, 10), 22, GamePalette.COLOR_HUD_ACCENT, HORIZONTAL_ALIGNMENT_CENTER, _content.size.x - 120.0, 3, 36))

	var svc := _get_services()
	var sfx_v := svc.get_sound_fx_volume()
	var mus_v := svc.get_music_volume()
	var stun_on := svc.is_stun_enabled_global()

	_add_button("(1) SFX VOLUME:   %d%%" % int(roundf(sfx_v * 100.0)), Vector2(220, 78), _cycle_sfx_volume, GamePalette.COLOR_HUD_TEXT, 21)
	_add_button("(2) MUSIC VOLUME: %d%%" % int(roundf(mus_v * 100.0)), Vector2(220, 152), _cycle_music_volume, GamePalette.COLOR_HUD_TEXT, 21)
	_add_button("(3) SHATTER STUN: %s" % ("ON" if stun_on else "OFF"), Vector2(220, 226), _toggle_stun_rule, GamePalette.COLOR_HUD_GREEN, 21)

	_add_button("(ESC) BACK TO TITLE", Vector2(220, 408), _show_main, GamePalette.COLOR_HUD_GOLD, 21)


func _build_keys_menu() -> void:
	_title_label.text = "KEY LAYOUTS"
	var actions := ActionCatalog.bindable_actions()
	_content.add_child(UIKit.make_label("PRESS 1-%d TO REBIND AN ACTION" % maxi(1, actions.size()), Vector2(60, 6), 20, GamePalette.COLOR_HUD_ACCENT, HORIZONTAL_ALIGNMENT_CENTER, _content.size.x - 120.0, 3, 34))

	var audio_port: AudioPort = audio if audio != null else LegacyGameServicesPorts.audio_bridge(_get_services())
	for i in range(actions.size()):
		var action_name: String = actions[i]
		var key_name := _primary_key_name(action_name)
		var idx := i + 1
		var row_y := 54.0 + float(i) * 68.0
		var row_cb := func(): _begin_rebind(action_name)
		var btn := UIKit.make_button_with_audio("(%d) %-16s :  %s" % [idx, ActionCatalog.label_for(action_name), key_name], Rect2(170, row_y, 540, 52), 20, GamePalette.COLOR_HUD_TEXT, row_cb, audio_port, true)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		for st_name in ["normal", "hover", "pressed", "focus"]:
			var sb: StyleBoxFlat = btn.get_theme_stylebox(st_name).duplicate() as StyleBoxFlat
			if sb != null:
				sb.content_margin_left = 28
				btn.add_theme_stylebox_override(st_name, sb)
		btn.position.x = (_content.size.x - btn.size.x) * 0.5
		_content.add_child(btn)

	var reset_y: float = maxf(412.0, 54.0 + float(actions.size()) * 68.0 + 18.0)
	var save_y: float = reset_y + 66.0
	_add_button("(0) RESET DEFAULTS", Vector2(220, reset_y), _reset_keys, GamePalette.COLOR_HUD_ACCENT, 19)
	_add_button("(ESC) SAVE & BACK", Vector2(220, save_y), func(): _save_and_back(), GamePalette.COLOR_HUD_GREEN, 19)
	var shortcut_hint: String = "Click a row or press 1-%d, then press the new key. ESC cancels." % mini(actions.size(), 9) if actions.size() <= 9 else "Click a row to rebind, then press the new key. ESC cancels."
	_show_status(shortcut_hint)
	# Show OS-appropriate config file location (e.g. ~/.config/godot-pango/config.json on Linux).
	var p := _get_services().get_keybindings_config_path()
	var home := OS.get_environment("HOME")
	if home != "" and p.begins_with(home):
		p = "~" + p.substr(home.length())
	_content.add_child(UIKit.make_label("Config: " + p, Vector2(40, save_y + 56.0), 14, GamePalette.COLOR_HUD_ACCENT, HORIZONTAL_ALIGNMENT_CENTER, _content.size.x - 80.0, 2, 28))


func _primary_key_name(action_name: String) -> String:
	return UIKit.action_primary_key_name(action_name)


func _begin_rebind(action_name: String) -> void:
	selected_action = action_name
	waiting_for_key = true
	_show_status("Press a key for %s ... (ESC to cancel)" % action_name.to_upper())


func _reset_keys() -> void:
	waiting_for_key = false
	_get_services().reset_keybindings_to_default()
	_rebuild_content()


func _save_and_back() -> void:
	waiting_for_key = false
	selected_action = ""
	if _get_services().save_keybindings():
		_title_label.text = "PANGO"
		_show_main()
	else:
		_show_status("Save failed (config protected or unwritable); keys kept for this session")


# ---------------------------------------------------------------------------
# Actions
# ---------------------------------------------------------------------------


func _do_start() -> void:
	emit_signal("start_game")


func _cycle_sfx_volume() -> void:
	_get_settings().cycle_sfx_volume()
	if current_mode == Mode.CONFIGURE:
		_rebuild_content()


func _cycle_music_volume() -> void:
	_get_settings().cycle_music_volume()
	if current_mode == Mode.CONFIGURE:
		_rebuild_content()


func _toggle_stun_rule() -> void:
	_get_settings().toggle_stun_rule()
	if current_mode == Mode.CONFIGURE:
		_rebuild_content()


func _cycle_window_mode() -> void:
	_get_settings().cycle_window_mode()
	_rebuild_content()


func _quit_game() -> void:
	var tree := get_tree()
	if tree != null:
		tree.quit()


# ---------------------------------------------------------------------------
# Keyboard handling (mirrors reference TitleScreen _input pattern)
# ---------------------------------------------------------------------------


func _input(event: InputEvent) -> void:
	# The peck action (whatever key/button it is bound to) starts the game from
	# the title screen, replacing Enter. Works for keyboard and gamepad alike.
	if current_mode == Mode.MAIN and not waiting_for_key and event.is_action_pressed("action_peck"):
		_play_click()
		_do_start()
		_consume_input_event()
		return
	if not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if not ke.pressed or ke.is_echo():
		return

	if waiting_for_key:
		if ke.keycode == KEY_ESCAPE:
			_play_click()
			waiting_for_key = false
			selected_action = ""
			_rebuild_content()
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
	# Enter/Space no longer start: the rebindable peck action starts (see _input).
	match ke.keycode:
		KEY_S:
			_play_click()
			_do_start()
			_consume_input_event()
		KEY_1:
			_play_click()
			current_mode = Mode.CONFIGURE
			_rebuild_content()
			_consume_input_event()
		KEY_2:
			_play_click()
			current_mode = Mode.KEYS
			_rebuild_content()
			_consume_input_event()
		KEY_3:
			_play_click()
			_cycle_window_mode()
			_consume_input_event()
		KEY_ESCAPE:
			_quit_game()
			_consume_input_event()


func _handle_configure_input(ke: InputEventKey) -> void:
	match ke.keycode:
		KEY_ESCAPE:
			_title_label.text = "PANGO"
			_show_main()
			_consume_input_event()
		KEY_1:
			_play_click()
			_cycle_sfx_volume()
			_consume_input_event()
		KEY_2:
			_play_click()
			_cycle_music_volume()
			_consume_input_event()
		KEY_3:
			_play_click()
			_toggle_stun_rule()
			_consume_input_event()


func _handle_keys_input(ke: InputEventKey) -> void:
	match ke.keycode:
		KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER:
			_play_click()
			_save_and_back()
			_consume_input_event()
		KEY_0:
			_play_click()
			_reset_keys()
			_consume_input_event()
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9:
			var actions := ActionCatalog.bindable_actions()
			var idx := ke.keycode - KEY_1
			if idx >= 0 and idx < actions.size():
				_play_click()
				_begin_rebind(actions[idx])
			_consume_input_event()


func _assign_key(ke: InputEventKey) -> void:
	if selected_action == "" or not InputMap.has_action(selected_action):
		return
	var svc := _get_services()
	_play_click()
	if svc.is_game_manager_available():
		svc.rebind_action_key(selected_action, ke)
		var saved: bool = svc.save_keybindings()
		waiting_for_key = false
		selected_action = ""
		_rebuild_content()
		_show_status("Key updated and saved!" if saved else "Key applied for session; config save failed (protected/unwritable)")
	else:
		InputBindingService.try_rebind_action_key(selected_action, ke)
		waiting_for_key = false
		selected_action = ""
		_rebuild_content()
		_show_status("Key applied for session (no settings service)")


func _consume_input_event() -> void:
	UIKit.consume_input_event(self)
