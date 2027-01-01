class_name UIKit
extends RefCounted

## Shared crisp arcade UI construction helpers (Sopwith-style programmatic
## CanvasLayer menus/HUD with consistent fonts, outlines, cards, and buttons).


static func make_label(text: String, pos: Vector2, font_size: int, color: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0, outline: int = 3, height: float = -1.0) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	var w := width if width > 0.0 else 800.0
	var h := height if height > 0.0 else float(font_size) * 1.45
	l.size = Vector2(w, h)
	l.add_theme_font_override("font", GameDrawing.hud_font())
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", GamePalette.COLOR_UI_LABEL_OUTLINE)
	l.add_theme_constant_override("outline_size", outline)
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func make_wrapped_label(text: String, pos: Vector2, size: Vector2, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.grow_horizontal = Control.GROW_DIRECTION_END
	l.grow_vertical = Control.GROW_DIRECTION_END
	l.add_theme_font_override("font", GameDrawing.hud_font())
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", GamePalette.COLOR_UI_LABEL_OUTLINE_ALT)
	l.add_theme_constant_override("outline_size", 2)
	# Apply anchors/offsets LAST so Label's minimum-size recalculation cannot widen size.x.
	l.anchor_left = 0.0
	l.anchor_top = 0.0
	l.anchor_right = 0.0
	l.anchor_bottom = 0.0
	l.offset_left = pos.x
	l.offset_top = pos.y
	l.offset_right = pos.x + size.x
	l.offset_bottom = pos.y + size.y
	return l


## Shared overlay shell: full-rect root + dim backdrop + centered card panel.
## Returns the card; callers add their content to it.
static func make_overlay_shell(host: Node, card_rect: Rect2, border: Color, bg: Color, dim_color: Color, radius: int = 14, root_name: String = "") -> Panel:
	return make_overlay_handle(host, card_rect, border, bg, dim_color, radius, root_name).card


static func make_overlay_handle(host: Node, card_rect: Rect2, border: Color, bg: Color, dim_color: Color, radius: int = 14, root_name: String = "") -> OverlayHandle:
	var root_c := Control.new()
	if root_name != "":
		root_c.name = root_name
	root_c.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_c.mouse_filter = Control.MOUSE_FILTER_STOP
	host.add_child(root_c)
	var dim := ColorRect.new()
	dim.size = GameTuning.DESIGN_SIZE
	dim.color = dim_color
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_c.add_child(dim)
	var card := make_panel(card_rect, border, bg, radius)
	root_c.add_child(card)
	return OverlayHandle.new(root_c, card)


## Mark the current input event handled (shared overlay input consumption).
static func consume_input_event(node: Node) -> void:
	var vp := node.get_viewport()
	if vp != null:
		vp.set_input_as_handled()


static func make_panel(rect: Rect2, border: Color = GamePalette.COLOR_PANEL_EDGE, bg: Color = GamePalette.COLOR_PANEL_BG, radius: int = 10) -> Panel:
	var p := Panel.new()
	p.position = rect.position
	p.size = rect.size
	p.add_theme_stylebox_override("panel", GameDrawing.make_card_style(bg, border, radius, 2))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


static func make_button_with_audio(text: String, rect: Rect2, font_size: int, accent: Color, callback: Callable, audio: AudioPort, focusable: bool = false) -> Button:
	var on_clicked: Callable = func() -> void:
		if audio != null:
			audio.play_sfx(SfxCatalog.Event.UI_SELECT)
		if callback.is_valid():
			callback.call()
	return _build_button(text, rect, font_size, accent, on_clicked, focusable)


static func _build_button(text: String, rect: Rect2, font_size: int, accent: Color, on_clicked: Callable, focusable: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.position = rect.position
	b.size = rect.size
	b.custom_minimum_size = rect.size
	b.focus_mode = Control.FOCUS_ALL if focusable else Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", GameDrawing.hud_font())
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_color_override("font_color", accent)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", GamePalette.COLOR_UI_BUTTON_PRESSED_TEXT)

	var normal := GameDrawing.make_card_style(GamePalette.COLOR_UI_BUTTON_BG, GamePalette.with_alpha(accent, 0.65), 8, 2)
	var hover := GameDrawing.make_card_style(GamePalette.COLOR_UI_BUTTON_HOVER_BG, accent, 8, 2)
	var pressed := GameDrawing.make_card_style(accent, accent.lightened(0.4), 8, 2)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("focus", hover)
	if on_clicked.is_valid():
		b.pressed.connect(on_clicked)
	return b


static func make_stat_row(
	parent: Control,
	caption: String,
	value: String,
	caption_rect: Rect2,
	value_rect: Rect2,
	caption_font: int,
	value_font: int,
	caption_color: Color,
	value_color: Color,
	caption_outline: int = 2,
	value_outline: int = 3,
) -> void:
	parent.add_child(make_label(caption, caption_rect.position, caption_font, caption_color, HORIZONTAL_ALIGNMENT_LEFT, caption_rect.size.x, caption_outline, caption_rect.size.y))
	parent.add_child(make_label(value, value_rect.position, value_font, value_color, HORIZONTAL_ALIGNMENT_RIGHT, value_rect.size.x, value_outline, value_rect.size.y))


static func make_icon_rect(sprite_name: String, min_size: Vector2, pos: Vector2 = Vector2.ZERO, explicit_size: bool = false) -> TextureRect:
	var icon_rect := TextureRect.new()
	icon_rect.texture = GameDrawing.svg_texture(sprite_name)
	icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_rect.custom_minimum_size = min_size
	icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if explicit_size:
		icon_rect.position = pos
		icon_rect.size = min_size
	return icon_rect


## Display name of the first keyboard key bound to an action (e.g. "Space"),
## for menu labels that follow the player's configured keys. Falls back to the
## uppercased action name when no keyboard event is bound.
static func action_primary_key_name(action_name: String) -> String:
	for e in InputMap.action_get_events(action_name):
		if e is InputEventKey:
			var ke := e as InputEventKey
			var code := ke.physical_keycode if ke.physical_keycode != 0 else ke.keycode
			if code != 0:
				return OS.get_keycode_string(code)
	return ActionCatalog.label_for(action_name).to_upper()


static func action_key_names(action_name: String, separator: String = " / ") -> String:
	var names: Array[String] = []
	for e in InputMap.action_get_events(action_name):
		if e is InputEventKey:
			var ke := e as InputEventKey
			var code := ke.physical_keycode if ke.physical_keycode != 0 else ke.keycode
			if code != 0:
				var key_name := OS.get_keycode_string(code)
				if not names.has(key_name):
					names.append(key_name)
	if names.is_empty():
		return ActionCatalog.label_for(action_name).to_upper()
	return separator.join(names)


static func make_bar_widget(rect: Rect2, bg: Color) -> UIBarWidget:
	var bg_rect := ColorRect.new()
	bg_rect.position = rect.position
	bg_rect.size = rect.size
	bg_rect.color = bg
	bg_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill := ColorRect.new()
	fill.position = Vector2.ZERO
	fill.size = Vector2(rect.size.x, rect.size.y)
	fill.color = GamePalette.COLOR_HUD_GOLD
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg_rect.add_child(fill)
	return UIBarWidget.new(bg_rect, fill, rect.size.x)
