class_name OverlayMenu
extends RefCounted

## Data-driven control-pane menu: entries own label, shortcut key(s), and
## callback. Building buttons and handling keyboard shortcuts read the same
## data so every activation plays exactly one click sound.


class Entry:
	extends RefCounted
	var keycodes: Array[int] = []
	var label: String = ""
	var callback: Callable = Callable()
	var accent: Color = Color.WHITE
	var parent: Control = null
	var pos: Vector2 = Vector2.ZERO
	var size: Vector2 = Vector2(440.0, 56.0)
	var font_size: int = 21
	var focusable: bool = true
	var alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER
	var left_padding: int = -1
	var play_click_on_key: bool = true

	func matches_key(code: int) -> bool:
		return keycodes.has(code)


var entries: Array[Entry] = []
var audio: AudioPort = null


func add_entry(
	label_text: String,
	callback: Callable,
	accent: Color,
	parent: Control,
	pos: Vector2,
	size: Vector2 = Vector2(440.0, 56.0),
	font_size: int = 21,
	focusable: bool = true,
	keycodes: Array[int] = [],
	alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER,
	left_padding: int = -1,
	play_click_on_key: bool = true,
) -> Entry:
	var entry := Entry.new()
	entry.label = label_text
	entry.callback = callback
	entry.accent = accent
	entry.parent = parent
	entry.pos = pos
	entry.size = size
	entry.font_size = font_size
	entry.focusable = focusable
	entry.keycodes = keycodes.duplicate()
	entry.alignment = alignment
	entry.left_padding = left_padding
	entry.play_click_on_key = play_click_on_key
	entries.append(entry)
	return entry


func add_shortcut(callback: Callable, keycodes: Array[int], play_click: bool = false) -> Entry:
	var entry := Entry.new()
	entry.callback = callback
	entry.keycodes = keycodes.duplicate()
	entry.play_click_on_key = play_click
	entries.append(entry)
	return entry


func build_buttons(audio_port: AudioPort) -> Array[Button]:
	audio = audio_port
	var buttons: Array[Button] = []
	for entry in entries:
		if entry.parent == null:
			continue
		var button := UIKit.make_button_with_audio(entry.label, Rect2(entry.pos, entry.size), entry.font_size, entry.accent, entry.callback, audio_port, entry.focusable)
		button.alignment = entry.alignment
		if entry.left_padding >= 0:
			for style_name in ["normal", "hover", "pressed", "focus"]:
				var sb: StyleBoxFlat = button.get_theme_stylebox(style_name).duplicate() as StyleBoxFlat
				if sb != null:
					sb.content_margin_left = entry.left_padding
					button.add_theme_stylebox_override(style_name, sb)
		if entry.alignment == HORIZONTAL_ALIGNMENT_LEFT and entry.pos.x >= 0.0:
			pass
		entry.parent.add_child(button)
		buttons.append(button)
	return buttons


func handle_key_event(ke: InputEventKey) -> bool:
	if ke == null or not ke.pressed or ke.is_echo():
		return false
	for entry in entries:
		if not entry.matches_key(int(ke.keycode)):
			continue
		if entry.play_click_on_key and audio != null:
			audio.play_sfx(SfxCatalog.Event.UI_SELECT)
		var cb: Callable = entry.callback
		if cb.is_valid():
			cb.call()
		return true
	return false


func entry_for_label_prefix(prefix: String) -> Entry:
	for entry in entries:
		if entry.label.begins_with(prefix):
			return entry
	return null
