class_name State
extends Node

## Base FSM state — mirrors the reference project's FSM contract.

signal finished(next_state_name: StringName)

var state_machine: StateMachine = null
var services: GameServices = null
var audio: AudioPort = null
var _legacy_audio_bridge: AudioPort = null


func get_services() -> GameServices:
	return services


## Typed audio for production states: the injected port when present,
## else a cached legacy bridge over the configured GameServices facade.
## Never performs a global service lookup.
func audio_port() -> AudioPort:
	if audio != null:
		return audio
	if services != null:
		if services.audio != null:
			return services.audio
		if _legacy_audio_bridge == null:
			_legacy_audio_bridge = LegacyGameServicesPorts.audio_bridge(services)
		return _legacy_audio_bridge
	return null


func enter() -> void:
	pass


func exit() -> void:
	pass


func update(_delta: float) -> void:
	pass


func physics_update(_delta: float) -> void:
	pass
