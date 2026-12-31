class_name BoardServicePorts
extends RefCounted

## Typed service subset handed to board systems (no graphics port).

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


static func from_app(ports: AppPorts) -> BoardServicePorts:
	if ports == null:
		return BoardServicePorts.new()
	return BoardServicePorts.new(ports.run, ports.settings, ports.audio, ports.effects, ports.log_port)
