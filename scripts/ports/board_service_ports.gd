class_name BoardServicePorts
extends RefCounted

## Typed service subset handed to board systems (no graphics port).
## AppPorts extends this type, so production composition passes the same bundle.

var run: RunStatePort = null
var settings: SettingsPort = null
var audio: AudioPort = null
var effects: EffectsPort = null
var log_port: LogPort = null


func _init(
	p_run: RunStatePort = null,
	p_settings: SettingsPort = null,
	p_audio: AudioPort = null,
	p_effects: EffectsPort = null,
	p_log_port: LogPort = null,
) -> void:
	run = p_run
	settings = p_settings
	audio = p_audio
	effects = p_effects
	log_port = p_log_port


func is_empty() -> bool:
	return run == null and settings == null and audio == null and effects == null and log_port == null
