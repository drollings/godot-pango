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

const SAVE_PATH := "user://save.cfg"  ## Legacy settings file (migration source only; settings now live in the OS config JSON).
const LEGACY_KEYBINDINGS_CFG := "user://keybindings.cfg"
const CONFIG_SUBDIR := "godot-pango"
const CONFIG_FILENAME := "config.json"
const RE_BINDABLE_ACTIONS: Array[String] = [
	"move_up", "move_down", "move_left", "move_right", "action_peck",
]

var game_fsm: StateMachine = null
var game_state: StringName = &"title"

var score: int = 0
var high_score: int = 0
var high_score_at_run_start: int = 0
var lives: int = GameConfig.STARTING_LIVES
var current_round: int = 1
var is_paused: bool = false

var sound_fx_volume: float = 0.8
var music_volume: float = 0.4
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

func _ready() -> void:
	_ensure_default_input_actions()
	load_game()
	_load_keybindings()
	reset_game()
	_init_game_fsm()

func _init_game_fsm() -> void:
	var GameStateMachineClass := load("res://scripts/states/game/game_state_machine.gd") as GDScript
	game_fsm = GameStateMachineClass.new() as StateMachine
	game_fsm.name = "GameStateMachine"
	game_fsm.set("self_driven", false)

	var state_paths := {
		"Title": "res://scripts/states/game/title_state.gd",
		"Playing": "res://scripts/states/game/playing_state.gd",
		"Paused": "res://scripts/states/game/paused_state.gd",
		"GameOver": "res://scripts/states/game/game_over_state.gd",
		"LevelComplete": "res://scripts/states/game/level_complete_state.gd",
	}
	for state_name in state_paths:
		var script := load(state_paths[state_name]) as GDScript
		var state_node := script.new() as State
		state_node.name = state_name
		game_fsm.add_child(state_node)

	add_child(game_fsm)
	if game_fsm.has_signal("game_state_changed"):
		game_fsm.connect("game_state_changed", _on_game_state_changed)
	game_fsm.initialize(&"title")

func _on_game_state_changed(state_name: String) -> void:
	game_state = StringName(state_name)
	game_state_changed.emit(game_state)

func get_current_game_state() -> String:
	return String(game_state)

func is_playing() -> bool:
	return game_state == &"playing"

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
		save_game()

	while score >= _next_extra_life_at:
		_next_extra_life_at += GameConfig.EXTRA_LIFE_SCORE_STEP
		if lives < GameConfig.MAX_LIVES_CAP:
			lives += 1
			lives_changed.emit(lives)
			extra_life_awarded.emit(lives)
			GameConfig.play_sfx_named("EXTRA_LIFE")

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

func toggle_mute_sfx() -> bool:
	if sound_fx_volume > 0.001:
		_mute_sfx_backup = sound_fx_volume
		sound_fx_volume = 0.0
	else:
		sound_fx_volume = _mute_sfx_backup if _mute_sfx_backup > 0.0 else 0.8
	var sm = GameConfig.sound()
	if sm != null:
		sm.call("set_sfx_volume", sound_fx_volume)
	save_game()
	return sound_fx_volume <= 0.001

# ---------------------------------------------------------------------------
# Persistence: game settings AND keybindings share ONE OS config JSON file
# (see get_keybindings_config_path): {"app", "version", "keybindings", "settings"}.
# save_game()/save_keybindings() each merge their section into the existing
# payload so neither overwrites the other. Legacy user://save.cfg is read once
# as a migration source when the JSON has no "settings" yet.
# ---------------------------------------------------------------------------

func _read_config_payload() -> Dictionary:
	var path := get_keybindings_config_path()
	if FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		if f != null:
			var raw := f.get_as_text()
			f.close()
			var parsed: Variant = JSON.parse_string(raw)
			if parsed is Dictionary:
				return parsed as Dictionary
	return {}

func _write_config_payload(payload: Dictionary) -> void:
	payload["app"] = "pango"
	payload["version"] = 1
	var abs_path := ProjectSettings.globalize_path(get_keybindings_config_path())
	DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
	var f := FileAccess.open(abs_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(payload, "\t", true) + "\n")
		f.close()
	else:
		push_warning("GameManager: could not write config to %s" % abs_path)

func save_game() -> void:
	var payload := _read_config_payload()
	payload["settings"] = {
		"high_score": high_score,
		"sound_fx_volume": sound_fx_volume,
		"music_volume": music_volume,
		"stun_enabled_global": stun_enabled_global,
	}
	_write_config_payload(payload)

func save_high_score() -> void:
	save_game()

func load_game() -> void:
	var payload := _read_config_payload()
	var settings: Variant = payload.get("settings", null)
	if settings is Dictionary:
		var sd := settings as Dictionary
		high_score = maxi(0, int(sd.get("high_score", 0)))
		sound_fx_volume = clampf(float(sd.get("sound_fx_volume", 0.8)), 0.0, 1.0)
		music_volume = clampf(float(sd.get("music_volume", 0.35)), 0.0, 1.0)
		stun_enabled_global = bool(sd.get("stun_enabled_global", true))
		return
	# Legacy migration: read user://save.cfg once, then persist into the JSON.
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	high_score = maxi(0, int(cfg.get_value("pango", "high_score", 0)))
	sound_fx_volume = clampf(float(cfg.get_value("pango", "sound_fx_volume", 0.8)), 0.0, 1.0)
	music_volume = clampf(float(cfg.get_value("pango", "music_volume", 0.35)), 0.0, 1.0)
	stun_enabled_global = bool(cfg.get_value("pango", "stun_enabled_global", true))
	save_game()

# ---------------------------------------------------------------------------
# Input map structure (reference-compatible actions + discrete grid actions)
# ---------------------------------------------------------------------------

static func _key_event(physical: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.device = -1
	e.physical_keycode = physical
	return e

static func _joy_button_event(button: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.device = -1
	e.button_index = button
	return e

static func _joy_axis_event(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.device = -1
	e.axis = axis
	e.axis_value = value
	return e

static func default_events_for(action: String) -> Array:
	match action:
		"move_up":
			return [_key_event(KEY_UP), _key_event(KEY_W), _joy_button_event(JOY_BUTTON_DPAD_UP), _joy_axis_event(JOY_AXIS_LEFT_Y, -1.0)]
		"move_down":
			return [_key_event(KEY_DOWN), _key_event(KEY_S), _joy_button_event(JOY_BUTTON_DPAD_DOWN), _joy_axis_event(JOY_AXIS_LEFT_Y, 1.0)]
		"move_left":
			return [_key_event(KEY_LEFT), _key_event(KEY_A), _joy_button_event(JOY_BUTTON_DPAD_LEFT), _joy_axis_event(JOY_AXIS_LEFT_X, -1.0)]
		"move_right":
			return [_key_event(KEY_RIGHT), _key_event(KEY_D), _joy_button_event(JOY_BUTTON_DPAD_RIGHT), _joy_axis_event(JOY_AXIS_LEFT_X, 1.0)]
		"action_peck", "action_kick", "action_shove":  ## action_kick/action_shove: legacy aliases.
			return [_key_event(KEY_SPACE), _key_event(KEY_Z), _key_event(KEY_X), _joy_button_event(JOY_BUTTON_A), _joy_button_event(JOY_BUTTON_X)]
		"pause":
			return [_key_event(KEY_P), _key_event(KEY_ESCAPE), _joy_button_event(JOY_BUTTON_START)]
		"restart":
			return [_key_event(KEY_R)]
		# Reference Sopwith-compatible actions (preserved in map).
		"pull_up":
			return [_key_event(KEY_COMMA)]
		"pull_down":
			return [_key_event(KEY_SLASH)]
		"throttle_up":
			return [_key_event(KEY_X)]
		"throttle_down":
			return [_key_event(KEY_Z)]
		"fire":
			return [_key_event(KEY_SPACE), _joy_button_event(JOY_BUTTON_A)]
		"bomb":
			return [_key_event(KEY_B)]
	return []

func _ensure_default_input_actions() -> void:
	var all_actions := RE_BINDABLE_ACTIONS + ["action_shove", "pause", "restart", "pull_up", "pull_down", "throttle_up", "throttle_down", "fire", "bomb"]
	for action in all_actions:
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
	var base := ""
	match OS.get_name():
		"macOS":
			base = OS.get_environment("HOME").path_join("Library/Application Support")
		"Windows":
			base = OS.get_environment("APPDATA")
			if base == "":
				base = OS.get_environment("HOME").path_join("AppData/Roaming")
		"Android":
			base = OS.get_data_dir()
		_:
			# Linux and other Unix-like OSes
			var xdg := OS.get_environment("XDG_CONFIG_HOME")
			if xdg != "":
				base = xdg
			else:
				base = OS.get_environment("HOME").path_join(".config")
	if base == "" or base == "/":
		return ProjectSettings.globalize_path("user://" + CONFIG_FILENAME)
	return base.path_join(CONFIG_SUBDIR).path_join(CONFIG_FILENAME)

func _load_keybindings() -> void:
	# 1) Preferred OS config JSON (unified payload shared with game settings).
	var data := _read_config_payload()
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
func save_keybindings() -> void:
	var kb: Dictionary = {}
	for action_name in RE_BINDABLE_ACTIONS:
		var key_arr: Array = []
		for e in InputMap.action_get_events(action_name):
			if e is InputEventKey:
				var ke := e as InputEventKey
				key_arr.append({"physical_keycode": ke.physical_keycode, "keycode": ke.keycode})
		if not key_arr.is_empty():
			kb[action_name] = key_arr
	var payload := _read_config_payload()  # preserve any "settings" section
	payload["keybindings"] = kb
	_write_config_payload(payload)

func reset_keybindings_to_default() -> void:
	for action_name in RE_BINDABLE_ACTIONS:
		if not InputMap.has_action(action_name):
			InputMap.add_action(action_name, 0.35)
		InputMap.action_erase_events(action_name)
		for ev in default_events_for(action_name):
			InputMap.action_add_event(action_name, ev)
	save_keybindings()
