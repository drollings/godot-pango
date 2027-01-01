class_name GameOverlay
extends CanvasLayer

## Common base for menu overlays: typed ports only, shared click/input helpers.

var ports: AppPorts = null
var run: RunStatePort = null
var settings: SettingsPort = null
var audio: AudioPort = null
var graphics: GraphicsPort = null
var settings_controller: SettingsController = null


func configure_ports(p_ports: AppPorts) -> void:
	ports = p_ports
	settings_controller = null
	if p_ports != null:
		run = p_ports.run
		settings = p_ports.settings
		audio = p_ports.audio
		graphics = p_ports.graphics
	else:
		run = null
		settings = null
		audio = null
		graphics = null


func _ensure_ports() -> void:
	if ports != null:
		return
	configure_ports(AppPorts.for_tree(Engine.get_main_loop() as SceneTree))


func _run_port() -> RunStatePort:
	_ensure_ports()
	return run


func _settings_port() -> SettingsPort:
	_ensure_ports()
	return settings


func _audio_port() -> AudioPort:
	_ensure_ports()
	return audio


func _graphics_port() -> GraphicsPort:
	_ensure_ports()
	return graphics


func _play_click() -> void:
	var a := _audio_port()
	if a != null:
		a.play_sfx(SfxCatalog.Event.UI_SELECT)


func _get_settings() -> SettingsController:
	if settings_controller == null:
		settings_controller = SettingsController.new(_settings_port(), _graphics_port())
		settings_controller.persistence_changed.connect(_on_persistence_changed)
	return settings_controller


func _on_persistence_changed(_ok: bool, _section: StringName) -> void:
	pass


func _consume_input_event() -> void:
	UIKit.consume_input_event(self)


func setup_overlay_context(_context: OverlayContext) -> void:
	pass


func signal_bindings() -> Array[OverlayBinding]:
	return []


## True while this overlay captures the next keypress for rebinding.
func is_waiting_for_key() -> bool:
	return false


func grab_first_focus(search_root: Node) -> void:
	var btn := _find_first_button(search_root)
	if btn != null and btn.is_inside_tree():
		btn.grab_focus()
	elif btn != null:
		btn.call_deferred("grab_focus")


func _find_first_button(node: Node) -> Button:
	if node is Button:
		return node as Button
	for child in node.get_children():
		var found: Button = _find_first_button(child)
		if found != null:
			return found
	return null
