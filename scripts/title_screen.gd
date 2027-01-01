extends GameOverlay

## Arcade title screen with Start, Configure (volumes, stun rule, window mode),
## and Key Layouts rebinding — mirrors reference project's title screen flow.

signal start_game

enum Mode { MAIN, CONFIGURE, KEYS }
const KEY_ROWS_PER_PAGE := 9

var current_mode: int = Mode.MAIN
var waiting_for_key: bool = false


func is_waiting_for_key() -> bool:
	return waiting_for_key


var selected_action: String = ""
var _keys_page: int = 0
var _menu: OverlayMenu = null

var _card: Panel
var _title_label: Label
var _subtitle_label: Label
var _content: Control
var _status_label: Label


func signal_bindings() -> Array[OverlayBinding]:
	return [OverlayBinding.new(&"start_game", OverlayBinding.Action.START_GAME)]


func _on_persistence_changed(ok: bool, _section: StringName) -> void:
	if not ok:
		_show_status("Setting applied; save failed (config protected or unwritable)")


func _ready() -> void:
	layer = 20
	_build_shell()
	_rebuild_content()


func _build_shell() -> void:
	_card = UIKit.make_overlay_shell(self, Rect2(200, 78, 880, 806), GamePalette.COLOR_BORDER_GREEN, GamePalette.COLOR_UI_TITLE_BG, GamePalette.COLOR_UI_TITLE_DIM, 16, "OverlayRoot")
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Header accent bar
	var header_strip := ColorRect.new()
	header_strip.position = Vector2(3, 3)
	header_strip.size = Vector2(_card.size.x - 6, 116)
	header_strip.color = GamePalette.COLOR_UI_TITLE_HEADER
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
	_menu = OverlayMenu.new()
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
	_menu.build_buttons(_audio_port())
	grab_first_focus(_content)


func _show_main() -> void:
	waiting_for_key = false
	selected_action = ""
	_keys_page = 0
	current_mode = Mode.MAIN
	_rebuild_content()


func _build_main_menu() -> void:
	var hs := _run_port().get_high_score() if _run_port() != null else 0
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

	# Menu buttons (setup/control-pane rows)
	_menu.add_entry("(%s) START GAME" % UIKit.action_primary_key_name("action_peck"), _do_start, GamePalette.COLOR_HUD_GREEN, _content, Vector2(220, 230), Vector2(440, 56), 26, true, [KEY_S])
	_menu.add_entry(
		"(1) CONFIGURE",
		func():
			current_mode = Mode.CONFIGURE
			_rebuild_content(),
		GamePalette.COLOR_HUD_ACCENT,
		_content,
		Vector2(220, 308),
		Vector2(440, 56),
		22,
		true,
		[KEY_1]
	)
	_menu.add_entry(
		"(2) KEY LAYOUTS",
		func():
			current_mode = Mode.KEYS
			_keys_page = 0
			_rebuild_content(),
		GamePalette.COLOR_HUD_ACCENT,
		_content,
		Vector2(220, 380),
		Vector2(440, 56),
		22,
		true,
		[KEY_2]
	)

	var wname := _graphics_port().get_window_mode_name() if _graphics_port() != null else "Windowed"
	_menu.add_entry("(3) WINDOW: " + wname.to_upper(), _cycle_window_mode, GamePalette.COLOR_HUD_TEXT, _content, Vector2(220, 452), Vector2(440, 56), 21, true, [KEY_3])
	_menu.add_entry("(ESC) QUIT", _quit_game, GamePalette.COLOR_HUD_RED, _content, Vector2(220, 550), Vector2(440, 56), 22, true, [KEY_ESCAPE], HORIZONTAL_ALIGNMENT_CENTER, -1, false)


func _build_configure_menu() -> void:
	_title_label.text = "CONFIGURE"
	_content.add_child(UIKit.make_label("AUDIO & GAMEPLAY OPTIONS", Vector2(60, 10), 22, GamePalette.COLOR_HUD_ACCENT, HORIZONTAL_ALIGNMENT_CENTER, _content.size.x - 120.0, 3, 36))

	var settings_port := _settings_port()
	var sfx_v := settings_port.get_sound_fx_volume() if settings_port != null else GameTuning.DEFAULT_SFX_VOLUME
	var mus_v := settings_port.get_music_volume() if settings_port != null else GameTuning.DEFAULT_MUSIC_VOLUME
	var stun_on := settings_port.is_stun_enabled_global() if settings_port != null else true

	_menu.add_entry("(1) SFX VOLUME:   %d%%" % int(roundf(sfx_v * 100.0)), _cycle_sfx_volume, GamePalette.COLOR_HUD_TEXT, _content, Vector2(220, 78), Vector2(440, 56), 21, true, [KEY_1])
	_menu.add_entry("(2) MUSIC VOLUME: %d%%" % int(roundf(mus_v * 100.0)), _cycle_music_volume, GamePalette.COLOR_HUD_TEXT, _content, Vector2(220, 152), Vector2(440, 56), 21, true, [KEY_2])
	_menu.add_entry("(3) SHATTER STUN: %s" % ("ON" if stun_on else "OFF"), _toggle_stun_rule, GamePalette.COLOR_HUD_GREEN, _content, Vector2(220, 226), Vector2(440, 56), 21, true, [KEY_3])
	_menu.add_entry("(ESC) BACK TO TITLE", _show_main, GamePalette.COLOR_HUD_GOLD, _content, Vector2(220, 408), Vector2(440, 56), 21, true, [KEY_ESCAPE], HORIZONTAL_ALIGNMENT_CENTER, -1, false)


func _build_keys_menu() -> void:
	_title_label.text = "KEY LAYOUTS"
	var actions := ActionCatalog.bindable_actions()
	var page_count: int = maxi(1, int(ceil(float(actions.size()) / float(KEY_ROWS_PER_PAGE))))
	_keys_page = clampi(_keys_page, 0, page_count - 1)
	var page_start: int = _keys_page * KEY_ROWS_PER_PAGE
	var page_end: int = mini(actions.size(), page_start + KEY_ROWS_PER_PAGE)
	var visible_count: int = page_end - page_start
	_content.add_child(UIKit.make_label("PRESS 1-%d TO REBIND AN ACTION" % maxi(1, visible_count), Vector2(60, 6), 20, GamePalette.COLOR_HUD_ACCENT, HORIZONTAL_ALIGNMENT_CENTER, _content.size.x - 120.0, 3, 34))

	for local_i in range(visible_count):
		var action_name: String = actions[page_start + local_i]
		var key_name := _primary_key_name(action_name)
		var idx := local_i + 1
		var row_y := 54.0 + float(local_i) * 68.0
		var row_cb := func(): _begin_rebind(action_name)
		_menu.add_entry("(%d) %-16s :  %s" % [idx, ActionCatalog.label_for(action_name), key_name], row_cb, GamePalette.COLOR_HUD_TEXT, _content, Vector2(170, row_y), Vector2(540, 52), 20, true, [KEY_1 + local_i], HORIZONTAL_ALIGNMENT_LEFT, 28)

	var paging_y := 54.0 + float(visible_count) * 68.0
	if page_count > 1:
		if _keys_page > 0:
			_menu.add_entry(
				"(B) PREVIOUS PAGE",
				func():
					_keys_page -= 1
					_rebuild_content(),
				GamePalette.COLOR_HUD_ACCENT,
				_content,
				Vector2(170, paging_y),
				Vector2(260, 48),
				18,
				true,
				[KEY_B]
			)
		if _keys_page < page_count - 1:
			_menu.add_entry(
				"(N) NEXT PAGE",
				func():
					_keys_page += 1
					_rebuild_content(),
				GamePalette.COLOR_HUD_ACCENT,
				_content,
				Vector2(450, paging_y),
				Vector2(260, 48),
				18,
				true,
				[KEY_N]
			)
		paging_y += 58.0

	var reset_y: float = maxf(412.0, paging_y + 18.0)
	var save_y: float = reset_y + 66.0
	_menu.add_entry("(0) RESET DEFAULTS", _reset_keys, GamePalette.COLOR_HUD_ACCENT, _content, Vector2(220, reset_y), Vector2(440, 56), 19, true, [KEY_0])
	_menu.add_entry("(ESC) SAVE & BACK", func(): _save_and_back(), GamePalette.COLOR_HUD_GREEN, _content, Vector2(220, save_y), Vector2(440, 56), 19, true, [KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER])
	var shortcut_hint: String = "Click a row or press 1-%d, then press the new key. ESC cancels." % mini(actions.size(), KEY_ROWS_PER_PAGE) if actions.size() <= KEY_ROWS_PER_PAGE else "Click a row or press 1-%d, then press the new key. ESC cancels. (N/B: pages)" % KEY_ROWS_PER_PAGE
	_show_status(shortcut_hint)
	# Show OS-appropriate config file location (e.g. ~/.config/godot-pango/config.json on Linux).
	var p := _settings_port().get_keybindings_config_path() if _settings_port() != null else ""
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
	_keys_page = 0
	var settings_port := _settings_port()
	if settings_port != null:
		settings_port.reset_keybindings_to_default()
	_rebuild_content()


func _save_and_back() -> void:
	waiting_for_key = false
	selected_action = ""
	if _settings_port() != null and _settings_port().save_keybindings():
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

	if _menu != null and _menu.handle_key_event(ke):
		_consume_input_event()


func _assign_key(ke: InputEventKey) -> void:
	if selected_action == "" or not InputMap.has_action(selected_action):
		return
	_play_click()
	var settings_port := _settings_port()
	var run_port := _run_port()
	var applied := false
	var saved := false
	if settings_port != null and run_port != null and run_port.has_run_state():
		applied = settings_port.try_rebind_action_key(selected_action, ke)
		if applied:
			saved = settings_port.save_keybindings()
	elif settings_port != null:
		applied = settings_port.try_rebind_action_key(selected_action, ke)
	if not applied and run_port != null and not run_port.has_run_state():
		applied = InputBindingService.try_rebind_action_key(selected_action, ke)
	waiting_for_key = false
	selected_action = ""
	_rebuild_content()
	if not applied:
		_show_status("Key rejected: choose a non-modifier key")
	elif run_port != null and run_port.has_run_state():
		_show_status("Key updated and saved!" if saved else "Key applied for session; config save failed (protected/unwritable)")
	else:
		_show_status("Key applied for session (no settings service)")
