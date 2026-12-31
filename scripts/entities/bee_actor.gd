class_name BeeActor
extends Node2D

## Narrow AI-facing controller contract shared by Enemy and custom bee
## actors driven by AIStateMachine. State scripts access only these typed
## fields/hooks.

var config: LevelConfig = null
var rng := RandomNumberGenerator.new()
var dead: bool = false

var telegraph_duration: float = GameTuning.SPAWN_TELEGRAPH_DURATION
var telegraph_total: float = GameTuning.SPAWN_TELEGRAPH_DURATION
var patrol_duration: float = 3.0
var chase_duration_total: float = GameTuning.CHASE_DURATION
var stun_duration_total: float = GameTuning.STUN_DURATION
var pending_stun_duration: float = 0.0
var stun_immunity_timer: float = 0.0

var dig_target_cell: Vector2i = Vector2i(-1, -1)
var dig_timer: float = 0.0


func complete_spawn() -> void:
	pass


func proximity_aggro_roll() -> bool:
	return false


func should_start_in_chase() -> bool:
	return false
