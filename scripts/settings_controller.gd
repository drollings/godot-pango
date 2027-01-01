class_name SettingsController
extends RefCounted

## Typed settings mutation owner shared by TitleScreen and PauseMenu:
## each operation applies the owning service once and persists once.
## In-memory values always apply immediately; a failed save is reported
## via persistence_changed and last_save_succeeded(), never silently
## claimed as saved and never reverted.

signal persistence_changed(ok: bool, section: StringName)

var settings: SettingsPort = null
var graphics: GraphicsPort = null
var _last_save_ok: bool = true


func _init(p_settings: SettingsPort = null, p_graphics: GraphicsPort = null) -> void:
	settings = p_settings
	graphics = p_graphics


func _resolve_settings() -> SettingsPort:
	if settings != null:
		return settings
	var ports: AppPorts = AppPorts.for_tree(Engine.get_main_loop() as SceneTree)
	settings = ports.settings
	if graphics == null:
		graphics = ports.graphics
	return settings


func _resolve_graphics() -> GraphicsPort:
	if graphics != null:
		return graphics
	_resolve_settings()
	if graphics == null:
		graphics = AppPorts.for_tree(Engine.get_main_loop() as SceneTree).graphics
	return graphics


func last_save_succeeded() -> bool:
	return _last_save_ok


func _persist(section: StringName) -> bool:
	var ok: bool = _resolve_settings().save_game()
	_last_save_ok = ok
	persistence_changed.emit(ok, section)
	return ok


func cycle_sfx_volume() -> float:
	var svc := _resolve_settings()
	var next_value: float = GameTuning.next_volume_step(svc.get_sound_fx_volume())
	svc.set_sfx_volume(next_value)
	_persist(&"sfx_volume")
	return next_value


func cycle_music_volume() -> float:
	var svc := _resolve_settings()
	var next_value: float = GameTuning.next_volume_step(svc.get_music_volume())
	svc.set_music_volume(next_value)
	_persist(&"music_volume")
	return next_value


func toggle_stun_rule() -> bool:
	var svc := _resolve_settings()
	var next_value := not svc.is_stun_enabled_global()
	svc.set_stun_enabled_global(next_value)
	_persist(&"stun_rule")
	return next_value


func cycle_window_mode() -> void:
	# GraphicsSettings applies and persists its additive JSON section itself.
	var gfx := _resolve_graphics()
	if gfx != null:
		gfx.cycle_window_mode()
