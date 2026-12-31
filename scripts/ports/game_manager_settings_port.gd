class_name GameManagerSettingsPort
extends SettingsPort

## Concrete settings port over the typed GameManager script plus the
## typed audio output port. One-way edge: settings -> audio base only.

const ManagerScript = preload("res://scripts/game_manager.gd")

var manager: ManagerScript = null
var audio: AudioPort = null


func _init(p_manager: ManagerScript = null, p_audio: AudioPort = null) -> void:
	manager = p_manager
	audio = p_audio


func is_stun_enabled_global() -> bool:
	return manager.stun_enabled_global if manager != null else true


func set_stun_enabled_global(value: bool) -> void:
	if manager != null:
		manager.stun_enabled_global = value


func get_sound_fx_volume() -> float:
	return manager.sound_fx_volume if manager != null else GameTuning.DEFAULT_SFX_VOLUME


func get_music_volume() -> float:
	return manager.music_volume if manager != null else GameTuning.DEFAULT_MUSIC_VOLUME


func store_sound_fx_volume(value: float) -> void:
	if manager != null:
		manager.store_sound_fx_volume(value)


func store_music_volume(value: float) -> void:
	if manager != null:
		manager.store_music_volume(value)


func set_sfx_volume(linear: float) -> void:
	store_sound_fx_volume(linear)
	if audio != null:
		audio.apply_sfx_volume(linear)


func set_music_volume(linear: float) -> void:
	store_music_volume(linear)
	if audio != null:
		audio.apply_music_volume(linear)


func save_game() -> bool:
	return manager.save_game() if manager != null else false


func load_game() -> void:
	if manager == null:
		return
	manager.load_game()
	if audio != null:
		audio.apply_volumes_from_settings()
	settings_loaded.emit()


func save_keybindings() -> bool:
	return manager.save_keybindings() if manager != null else false


func reset_keybindings_to_default() -> void:
	if manager != null:
		manager.reset_keybindings_to_default()


func rebind_action_key(action_name: String, ke: InputEventKey) -> void:
	if manager != null:
		manager.rebind_action_key(action_name, ke)


func try_rebind_action_key(action_name: String, ke: InputEventKey) -> bool:
	return manager.try_rebind_action_key(action_name, ke) if manager != null else false


func get_keybindings_config_path() -> String:
	return ManagerScript.get_keybindings_config_path()
