class_name SettingsPort
extends RefCounted

## Typed settings role port. Base defaults never pretend a save succeeded.

signal settings_loaded


func is_stun_enabled_global() -> bool:
	return true


func set_stun_enabled_global(_value: bool) -> void:
	pass


func get_sound_fx_volume() -> float:
	return GameTuning.DEFAULT_SFX_VOLUME


func get_music_volume() -> float:
	return GameTuning.DEFAULT_MUSIC_VOLUME


func store_sound_fx_volume(_value: float) -> void:
	pass


func store_music_volume(_value: float) -> void:
	pass


func set_sfx_volume(_linear: float) -> void:
	pass


func set_music_volume(_linear: float) -> void:
	pass


func save_game() -> bool:
	return false


func load_game() -> void:
	pass


func save_keybindings() -> bool:
	return false


func reset_keybindings_to_default() -> void:
	pass


func rebind_action_key(action_name: String, ke: InputEventKey) -> void:
	try_rebind_action_key(action_name, ke)


func try_rebind_action_key(_action_name: String, _ke: InputEventKey) -> bool:
	return false


func get_keybindings_config_path() -> String:
	return ""
