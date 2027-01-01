class_name State
extends Node

## Base FSM state — mirrors the reference project's FSM contract.

signal finished(next_state_name: StringName)

var state_machine: StateMachine = null
var audio: AudioPort = null


## Typed audio for production states. Never performs a global service lookup.
func audio_port() -> AudioPort:
	return audio


func enter() -> void:
	pass


func exit() -> void:
	pass


func update(_delta: float) -> void:
	pass


func physics_update(_delta: float) -> void:
	pass
