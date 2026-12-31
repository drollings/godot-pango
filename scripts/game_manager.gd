extends Node

## GameManager — autoload singleton owning run state (score, high score, lives,
## round number), unified OS-config JSON persistence (settings + keybindings), input map defaults &
## keybinding persistence, and the high-level GameStateMachine.
##
## Mirrors the reference project's GameManager conventions (autoload singleton,
## signal-driven HUD updates, FSM-backed game state) adapted to Pango.

signal score_changed(new_score: int)
signal high_score_changed(new_high_score: int)
signal lives_changed(new_lives: int)
signal round_changed(new_round: int)
signal extra_life_awarded(new_lives: int)
signal screen_shake_requested(intensity: float)
signal hit_stop_requested(duration: float)
signal player_destroyed
signal game_state_changed(state_name: StringName)
signal diamond_bonus_awarded(points: int)

const CONFIG_MIGRATION_VERSION := 1  ## Legacy user:// config migration dispatch version.
const SAVE_PATH := "user://save.cfg"  ## Legacy settings file (migration source only; settings now live in the OS config JSON).
const LEGACY_KEYBINDINGS_CFG := "user://keybindings.cfg"
const CONFIG_SUBDIR := GameConfigPersistence.CONFIG_SUBDIR
const CONFIG_FILENAME := GameConfigPersistence.CONFIG_FILENAME
const GAME_STATE_MACHINE_SCRIPT := preload("res://scripts/states/game/game_state_machine.gd")
const GAME_STATE_SCRIPTS := {
	"Title": preload("res://scripts/states/game/title_state.gd"),
	"Playing": preload("res://scripts/states/game/playing_state.gd"),
	"Paused": preload("res://scripts/states/game/paused_state.gd"),
	"GameOver": preload("res://scripts/states/game/game_over_state.gd"),
	"LevelComplete": preload("res://scripts/states/game/level_complete_state.gd"),
}
static var RE_BINDABLE_ACTIONS: Array[String] = ActionCatalog.bindable_actions()

var game_fsm: StateMachine = null
var game_state: StringName = &"title"

var score: int = 0
var high_score: int = 0
var high_score_at_run_start: int = 0
var lives: int = GameConfig.STARTING_LIVES
var current_round: int = 1
var is_paused: bool = false

var sound_fx_volume: float = GameConfig.DEFAULT_SFX_VOLUME
var music_volume: float = GameConfig.DEFAULT_MUSIC_VOLUME
var stun_enabled_global: bool = true
var debug_hud: bool = false
var seed_base: int = 0

# Run-wide stats for the Game Over summary.
var total_enemies_crushed: int = 0
var best_chain_run: int = 0
var diamond_bonuses_run: int = 0
var last_round_summary: Dictionary = {}

var _next_extra_life_at: int = GameConfig.EXTRA_LIFE_FIRST_SCORE
var _mute_sfx_backup: float = -1.0
var _settings_dirty: bool = false  ## Coalesces high-score writes until a run/round boundary.
var _persistence: GameConfigPersistence = null  ## On-disk config payload IO (settings state stays here).

func _ready() -> void:
	_ensure_default_input_actions()
	load_game()
	_load_keybindings()
	reset_game()
	_init_game_fsm()

func _init_game_fsm() -> void:
	game_fsm = GAME_STATE_MACHINE_SCRIPT.new() as StateMachine
	game_fsm.name = "GameStateMachine"
	game_fsm.self_driven = false

	var state_services := GameServices.from_tree()
	for state_name in GAME_STATE_SCRIPTS:
		var script := GAME_STATE_SCRIPTS[state_name] as GDScript
		var state_node := script.new() as State
		state_node.name = state_name
		state_node.services = state_services
		game_fsm.add_child(state_node)

	add_child(game_fsm)
	if game_fsm.has_signal("game_state_changed"):
		game_fsm.connect("game_state_changed", _on_game_state_changed)
	game_fsm.initialize(&"title")

func _on_game_state_changed(state_name: StringName) -> void:
	game_state = StringName(state_name)
	game_state_changed.emit(game_state)

func get_current_game_state() -> String:
	return String(game_state)

func _transition_game(key: StringName) -> void:
	if game_fsm != null and game_fsm.is_active():
		game_fsm.transition_to(key)

func reset_game(reset_round: bool = true) -> void:
	score = 0
	lives = GameConfig.STARTING_LIVES
	high_score_at_run_start = high_score
	is_paused = false
	total_enemies_crushed = 0
	best_chain_run = 0
	diamond_bonuses_run = 0
	last_round_summary = {}
	_next_extra_life_at = GameConfig.EXTRA_LIFE_FIRST_SCORE
	if reset_round:
		current_round = 1
		round_changed.emit(current_round)
	score_changed.emit(score)
	lives_changed.emit(lives)

func add_score(points: int, _player_id: int = 0) -> void:
	if points <= 0:
		return
	score += points
	score_changed.emit(score)
	if score > high_score:
		high_score = score
		high_score_changed.emit(high_score)
		_settings_dirty = true

	while score >= _next_extra_life_at:
		_next_extra_life_at += GameConfig.EXTRA_LIFE_SCORE_STEP
		if lives < GameConfig.MAX_LIVES_CAP:
			lives += 1
			lives_changed.emit(lives)
			extra_life_awarded.emit(lives)
			GameServices.from_tree().play_sfx_named("EXTRA_LIFE")

func lose_life() -> int:
	lives = maxi(0, lives - 1)
	lives_changed.emit(lives)
	player_destroyed.emit()
	return lives

func set_lives(value: int) -> void:
	lives = maxi(0, value)
	lives_changed.emit(lives)

func next_round() -> int:
	current_round += 1
	round_changed.emit(current_round)
	return current_round

func get_extra_life_threshold() -> int:
	return _next_extra_life_at

func get_extra_life_progress() -> float:
	# Progress within the current extra-life band (uses current band span).
	var span := GameConfig.EXTRA_LIFE_SCORE_STEP if _next_extra_life_at > GameConfig.EXTRA_LIFE_FIRST_SCORE else GameConfig.EXTRA_LIFE_FIRST_SCORE
	var band_start := _next_extra_life_at - span
	return clampf(float(score - band_start) / float(maxi(1, span)), 0.0, 1.0)

func start_playing() -> void:
	is_paused = false
	_transition_game(&"playing")

func game_over() -> void:
	is_paused = false
	save_game()
	_transition_game(&"game_over")

func round_clear(summary: Dictionary) -> void:
	last_round_summary = summary
	is_paused = false
	save_game()
	_transition_game(&"level_complete")

func _exit_tree() -> void:
	if _settings_dirty:
		save_game()

func toggle_pause() -> void:
	if game_state == &"playing":
		_transition_game(&"paused")
	elif game_state == &"paused":
		start_playing()

func go_to_title() -> void:
	is_paused = false
	save_game()
	_transition_game(&"title")

func request_screen_shake(intensity: float) -> void:
	screen_shake_requested.emit(intensity)

func request_hit_stop(duration: float) -> void:
	hit_stop_requested.emit(duration)

func _get_persistence() -> GameConfigPersistence:
	if _persistence == null:
		_persistence = GameConfigPersistence.new(get_keybindings_config_path())
	return _persistence

func _read_config_result() -> ConfigReadResult:
	return _get_persistence().read_result()

func save_game() -> bool:
	var next_high_score := high_score
	var next_sfx_volume := sound_fx_volume
	var next_music_volume := music_volume
	var next_stun := stun_enabled_global
	var ok := _get_persistence().update_payload(func(payload: Dictionary) -> void:
		var raw_settings: Variant = payload.get("settings", null)
		var settings: Dictionary = (raw_settings as Dictionary).duplicate(true) if raw_settings is Dictionary else {}
		settings["high_score"] = next_high_score
		settings["sound_fx_volume"] = next_sfx_volume
		settings["music_volume"] = next_music_volume
		settings["stun_enabled_global"] = next_stun
		payload["settings"] = settings
	)
	if ok:
		_settings_dirty = false
	return ok

func load_game() -> void:
	var result := _read_config_result()
	if result.is_protected():
		high_score = 0
		sound_fx_volume = GameConfig.DEFAULT_SFX_VOLUME
		music_volume = 0.35
		stun_enabled_global = true
		return
	var payload := result.payload
	var settings: Variant = payload.get("settings", null)
	if settings is Dictionary:
		var sd := settings as Dictionary
		high_score = maxi(0, int(sd.get("high_score", 0)))
		sound_fx_volume = clampf(float(sd.get("sound_fx_volume", GameConfig.DEFAULT_SFX_VOLUME)), 0.0, 1.0)
		music_volume = clampf(float(sd.get("music_volume", 0.35)), 0.0, 1.0)
		stun_enabled_global = bool(sd.get("stun_enabled_global", true))
		return
	# Legacy migration: read user://save.cfg once, then persist into the JSON.
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	high_score = maxi(0, int(cfg.get_value("pango", "high_score", 0)))
	sound_fx_volume = clampf(float(cfg.get_value("pango", "sound_fx_volume", GameConfig.DEFAULT_SFX_VOLUME)), 0.0, 1.0)
	music_volume = clampf(float(cfg.get_value("pango", "music_volume", 0.35)), 0.0, 1.0)
	stun_enabled_global = bool(cfg.get_value("pango", "stun_enabled_global", true))
	save_game()

# ---------------------------------------------------------------------------
# Input map structure (reference-compatible actions + discrete grid actions)
# ---------------------------------------------------------------------------

static func default_events_for(action: String) -> Array:
	return ActionCatalog.default_events_for(action)

func _ensure_default_input_actions() -> void:
	for action in ActionCatalog.all_actions():
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.35)
		if InputMap.action_get_events(action).is_empty():
			for ev in default_events_for(action):
				InputMap.action_add_event(action, ev)

## OS-appropriate unified config file (keybindings + game settings) as plain JSON:
## Linux ~/.config/godot-pango/config.json (honors XDG_CONFIG_HOME),
## macOS ~/Library/Application Support/godot-pango/config.json,
## Windows %APPDATA%/godot-pango/config.json,
## Android <OS.get_data_dir()>/godot-pango/config.json (app-private data dir).
static func get_keybindings_config_path() -> String:
	return GameConfigPersistence.default_config_path()

func _load_keybindings() -> void:
	# 1) Preferred OS config JSON (unified payload shared with game settings).
	var result := _read_config_result()
	if result.is_protected():
		return
	var data := result.payload
	var kb: Variant = data.get("keybindings", null)
	if kb is Dictionary:
		var applied := false
		for action_name in RE_BINDABLE_ACTIONS:
			var src_name := action_name
			if action_name == "action_peck" and not (kb as Dictionary).has(action_name) and (kb as Dictionary).has("action_kick"):
				src_name = "action_kick"  ## Legacy saved keybinding migration.
			if not (kb as Dictionary).has(src_name):
				continue
			var arr: Variant = (kb as Dictionary)[src_name]
			if arr is Array and not (arr as Array).is_empty():
				var key_dicts: Array = []
				for entry in (arr as Array):
					if entry is Dictionary:
						key_dicts.append(entry)
				if not key_dicts.is_empty():
					_apply_saved_key_dicts(action_name, key_dicts)
					applied = true
		if applied:
			return
	# 2) Legacy user://keybindings.cfg fallback (migrated on next explicit save).
	var cfg := ConfigFile.new()
	if cfg.load(LEGACY_KEYBINDINGS_CFG) == OK:
		for action_name in RE_BINDABLE_ACTIONS:
			var pk := int(cfg.get_value("input", action_name + "_physical", 0))
			var kc := int(cfg.get_value("input", action_name + "_keycode", 0))
			if action_name == "action_peck" and pk == 0 and kc == 0:
				pk = int(cfg.get_value("input", "action_kick_physical", 0))  ## Legacy migration.
				kc = int(cfg.get_value("input", "action_kick_keycode", 0))
			if (pk > 0 or kc > 0) and InputMap.has_action(action_name):
				rebind_action_key(action_name, _key_event_pk_kc(pk, kc))

func _apply_saved_key_dicts(action_name: String, key_dicts: Array) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name, 0.35)
	# Preserve joypad bindings while replacing keyboard events with saved list.
	var keep_non_key: Array[InputEvent] = []
	for ev in InputMap.action_get_events(action_name):
		if not (ev is InputEventKey):
			keep_non_key.append(ev)
	InputMap.action_erase_events(action_name)
	for ev in keep_non_key:
		InputMap.action_add_event(action_name, ev)
	for entry in key_dicts:
		var d: Dictionary = entry as Dictionary
		var ev := InputEventKey.new()
		ev.device = -1
		ev.physical_keycode = int(d.get("physical_keycode", 0))
		ev.keycode = int(d.get("keycode", 0))
		InputMap.action_add_event(action_name, ev)

static func _key_event_pk_kc(pk: int, kc: int) -> InputEventKey:
	var e := InputEventKey.new()
	e.device = -1
	e.physical_keycode = pk
	e.keycode = kc
	return e

## Rebinds keyboard key for an action while keeping gamepad bindings intact.
func rebind_action_key(action_name: String, ke: InputEventKey) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name, 0.35)
	var keep_non_key: Array[InputEvent] = []
	for ev in InputMap.action_get_events(action_name):
		if not (ev is InputEventKey):
			keep_non_key.append(ev)
	InputMap.action_erase_events(action_name)
	for ev in keep_non_key:
		InputMap.action_add_event(action_name, ev)
	var new_ev := InputEventKey.new()
	new_ev.device = -1
	new_ev.physical_keycode = ke.physical_keycode if ke.physical_keycode != 0 else ke.keycode
	new_ev.keycode = ke.keycode
	InputMap.action_add_event(action_name, new_ev)

## Saves keybindings into the unified OS config JSON (merged with settings).
func save_keybindings() -> bool:
	var kb: Dictionary = {}
	for action_name in RE_BINDABLE_ACTIONS:
		var key_arr: Array = []
		for e in InputMap.action_get_events(action_name):
			if e is InputEventKey:
				var ke := e as InputEventKey
				key_arr.append({"physical_keycode": ke.physical_keycode, "keycode": ke.keycode})
		if not key_arr.is_empty():
			kb[action_name] = key_arr
	return _get_persistence().update_payload(func(payload: Dictionary) -> void:
		payload["keybindings"] = kb
	)

func reset_keybindings_to_default() -> void:
	for action_name in RE_BINDABLE_ACTIONS:
		if not InputMap.has_action(action_name):
			InputMap.add_action(action_name, 0.35)
		InputMap.action_erase_events(action_name)
		for ev in default_events_for(action_name):
			InputMap.action_add_event(action_name, ev)
	save_keybindings()
