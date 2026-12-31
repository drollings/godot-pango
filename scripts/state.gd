class_name State
extends Node

## Base FSM state — mirrors the reference project's FSM contract.

signal finished(next_state_name: StringName)

var state_machine: StateMachine = null
var services: GameServices = null

func get_services() -> GameServices:
	if services == null:
		services = GameServices.from_tree()
	return services

func enter() -> void:
	pass

func exit() -> void:
	pass

func handle_input(_event: InputEvent) -> void:
	pass

func update(_delta: float) -> void:
	pass

func physics_update(_delta: float) -> void:
	pass
