class_name SettingsController
extends RefCounted

## Typed settings mutation owner shared by TitleScreen and PauseMenu:
## each operation applies the owning service once and persists once.

var services: GameServices = null

func _init(p_services: GameServices = null) -> void:
	services = p_services

func _get_services() -> GameServices:
	if services == null:
		services = GameServices.from_tree()
	return services

func cycle_sfx_volume() -> float:
	var svc := _get_services()
	var next_value: float = GameTuning.next_volume_step(svc.get_sound_fx_volume())
	svc.set_sfx_volume(next_value)
	svc.save_game()
	return next_value

func cycle_music_volume() -> float:
	var svc := _get_services()
	var next_value: float = GameTuning.next_volume_step(svc.get_music_volume())
	svc.set_music_volume(next_value)
	svc.save_game()
	return next_value

func toggle_stun_rule() -> bool:
	var svc := _get_services()
	var next_value := not svc.is_stun_enabled_global()
	svc.set_stun_enabled_global(next_value)
	svc.save_game()
	return next_value

func cycle_window_mode() -> void:
	# GraphicsSettings applies and persists its additive JSON section itself.
	_get_services().cycle_window_mode()
