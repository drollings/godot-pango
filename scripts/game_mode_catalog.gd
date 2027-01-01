class_name GameModeCatalog
extends RefCounted

## Registry of the five game modes in FSM bootstrap order. GameManager state
## construction and Main overlay/panel sync are driven by these specs.

var _specs: Array[GameModeSpec] = []
var _by_key: Dictionary = {}

static var _shared: GameModeCatalog = null


static func shared() -> GameModeCatalog:
	if _shared == null:
		_shared = GameModeCatalog.new()
		_shared._build_builtins()
	return _shared


static func with_builtins() -> GameModeCatalog:
	var catalog := GameModeCatalog.new()
	catalog._build_builtins()
	return catalog


func _build_builtins() -> void:
	_specs.clear()
	_by_key.clear()
	var builtins: Array[GameModeSpec] = [
		GameModeSpec.new(&"title", "Title", preload("res://scripts/states/game/title_state.gd"), preload("res://scenes/title_screen.tscn"), false, false, &"title"),
		GameModeSpec.new(&"playing", "Playing", preload("res://scripts/states/game/playing_state.gd"), null, true, false, &"playing"),
		GameModeSpec.new(&"paused", "Paused", preload("res://scripts/states/game/paused_state.gd"), preload("res://scenes/pause_menu.tscn"), true, false, &"paused"),
		GameModeSpec.new(&"game_over", "GameOver", preload("res://scripts/states/game/game_over_state.gd"), preload("res://scenes/game_over.tscn"), true, false, &"game_over"),
		GameModeSpec.new(&"level_complete", "LevelComplete", preload("res://scripts/states/game/level_complete_state.gd"), preload("res://scenes/level_complete.tscn"), true, true, &"level_complete"),
	]
	for spec in builtins:
		register_spec(spec)


func register_spec(spec: GameModeSpec) -> bool:
	if spec == null or spec.key == &"" or _by_key.has(spec.key):
		return false
	_specs.append(spec)
	_by_key[spec.key] = spec
	return true


func spec_for_key(key: StringName) -> GameModeSpec:
	if not _by_key.has(key):
		return null
	return _by_key[key] as GameModeSpec


func state_specs() -> Array[GameModeSpec]:
	return _specs.duplicate()
