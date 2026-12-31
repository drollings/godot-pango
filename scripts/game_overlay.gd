class_name GameOverlay
extends CanvasLayer

## Common base for menu overlays: typed ports plus the legacy
## GameServices configuration seam (bridged once, cached).

var run: RunStatePort = null
var settings: SettingsPort = null
var audio: AudioPort = null
var graphics: GraphicsPort = null
var services: GameServices = null
var _legacy_ports: AppPorts = null
var _fallback_services: GameServices = null


func configure_overlay_ports(
	p_run: RunStatePort = null,
	p_settings: SettingsPort = null,
	p_audio: AudioPort = null,
	p_graphics: GraphicsPort = null,
) -> void:
	run = p_run
	settings = p_settings
	audio = p_audio
	graphics = p_graphics


func configure_services(p_services: GameServices) -> void:
	services = p_services
	if p_services == null:
		_legacy_ports = null
		run = null
		settings = null
		audio = null
		graphics = null
		return
	_legacy_ports = LegacyGameServicesPorts.wrap(p_services)
	run = _legacy_ports.run
	settings = _legacy_ports.settings
	audio = _legacy_ports.audio
	graphics = _legacy_ports.graphics


func _get_services() -> GameServices:
	if services != null:
		return services
	if _fallback_services == null:
		_fallback_services = GameServices.from_tree()
	return _fallback_services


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
