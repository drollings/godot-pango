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
signal debug_hud_changed(enabled: bool)

const CONFIG_MIGRATION_VERSION := 1  ## Legacy schema marker retained for external scripts; unified JSON migrations use GameConfigPersistence.SCHEMA_VERSION.
const SAVE_PATH := "user://save.cfg"  ## Legacy settings file (migration source only; settings now live in the OS config JSON).
const LEGACY_KEYBINDINGS_CFG := "user://keybindings.cfg"
const CONFIG_SUBDIR := GameConfigPersistence.CONFIG_SUBDIR
const CONFIG_FILENAME := GameConfigPersistence.CONFIG_FILENAME
const GAME_STATE_MACHINE_SCRIPT := preload("res://scripts/states/game/game_state_machine.gd")
static var GAME_STATE_SCRIPTS: Dictionary = _build_legacy_state_scripts()


static func _build_legacy_state_scripts() -> Dictionary:
	var out: Dictionary = {}
	for spec in GameModeCatalog.shared().state_specs():
		out[spec.node_name] = spec.state_script
	return out


static var RE_BINDABLE_ACTIONS: Array[String] = ActionCatalog.bindable_actions()

var game_fsm: StateMachine = null
var game_state: StringName = &"title"

var score: int = 0
var high_score: int = 0
var high_score_at_run_start: int = 0
var lives: int = GameTuning.STARTING_LIVES
var current_round: int = 1
var is_paused: bool:
	get:
		return game_state == &"paused"

var sound_fx_volume: float = GameTuning.DEFAULT_SFX_VOLUME
var music_volume: float = GameTuning.DEFAULT_MUSIC_VOLUME
var stun_enabled_global: bool = true
var debug_hud: bool = false:
	set(value):
		if debug_hud != value:
			debug_hud = value
			debug_hud_changed.emit(value)
var seed_base: int = 0

# Run-wide stats for the Game Over summary.
var total_enemies_crushed: int = 0
var best_chain_run: int = 0
var diamond_bonuses_run: int = 0
var last_round_summary: Dictionary = {}

var _next_extra_life_at: int = GameTuning.EXTRA_LIFE_FIRST_SCORE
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
		state_node.audio = state_services.audio
		game_fsm.add_child(state_node)

	add_child(game_fsm)
	if game_fsm.has_signal("game_state_changed"):
		game_fsm.connect("game_state_changed", _on_game_state_changed)
	game_fsm.initialize(&"title")
	game_state = game_fsm.current_key


func _on_game_state_changed(state_name: StringName) -> void:
	game_state = StringName(state_name)
	game_state_changed.emit(game_state)


func _transition_game(key: StringName) -> void:
	if game_fsm != null and game_fsm.is_active():
		game_fsm.transition_to(key)


func reset_game(reset_round: bool = true) -> void:
	score = 0
	lives = GameTuning.STARTING_LIVES
	high_score_at_run_start = high_score
	total_enemies_crushed = 0
	best_chain_run = 0
	diamond_bonuses_run = 0
	last_round_summary = {}
	_next_extra_life_at = GameTuning.EXTRA_LIFE_FIRST_SCORE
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
		_next_extra_life_at += GameTuning.EXTRA_LIFE_SCORE_STEP
		if lives < GameTuning.MAX_LIVES_CAP:
			lives += 1
			lives_changed.emit(lives)
			extra_life_awarded.emit(lives)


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


func get_extra_life_progress() -> float:
	# Progress within the current extra-life band (uses current band span).
	var span := GameTuning.EXTRA_LIFE_SCORE_STEP if _next_extra_life_at > GameTuning.EXTRA_LIFE_FIRST_SCORE else GameTuning.EXTRA_LIFE_FIRST_SCORE
	var band_start := _next_extra_life_at - span
	return clampf(float(score - band_start) / float(maxi(1, span)), 0.0, 1.0)


func start_playing() -> void:
	_transition_game(&"playing")


func game_over() -> void:
	save_game()
	_transition_game(&"game_over")


func round_clear(summary: Dictionary) -> void:
	last_round_summary = summary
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
	save_game()
	_transition_game(&"title")


func tick_game_fsm(delta: float) -> void:
	if game_fsm != null and game_fsm.is_active():
		game_fsm.tick(delta)


func get_sound_fx_volume() -> float:
	return sound_fx_volume


func get_music_volume() -> float:
	return music_volume


func store_sound_fx_volume(value: float) -> void:
	sound_fx_volume = clampf(value, 0.0, 1.0)


func store_music_volume(value: float) -> void:
	music_volume = clampf(value, 0.0, 1.0)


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
	var ok := _get_persistence().update_payload(
		func(payload: Dictionary) -> void:
			var raw_settings: Variant = payload["settings"] if payload.has("settings") else null
			payload["settings"] = (
				ConfigPayloadSchema
				. merge_settings(
					raw_settings,
					{
						"high_score": next_high_score,
						"sound_fx_volume": next_sfx_volume,
						"music_volume": next_music_volume,
						"stun_enabled_global": next_stun,
					}
				)
			)
	)
	if ok:
		_settings_dirty = false
	return ok


func load_game() -> void:
	var result := _read_config_result()
	if result.status == ConfigReadResult.Status.IO_ERROR:
		# Unreadable file: keep current in-memory settings untouched.
		return
	if result.is_protected():
		high_score = 0
		sound_fx_volume = GameTuning.DEFAULT_SFX_VOLUME
		music_volume = GameTuning.DEFAULT_MUSIC_VOLUME
		stun_enabled_global = true
		return
	var payload := result.payload
	var settings: Variant = payload["settings"] if payload.has("settings") else null
	if settings is Dictionary:
		var sd := settings as Dictionary
		var score_decoded: ConfigValueResult = ConfigPayloadSchema.decode_int(sd["high_score"] if sd.has("high_score") else null, 0, ConfigPayloadSchema.MAX_SAFE_JSON_INT)
		high_score = int(score_decoded.value) if score_decoded.ok else 0
		var sfx_decoded: ConfigValueResult = ConfigPayloadSchema.decode_float(sd["sound_fx_volume"] if sd.has("sound_fx_volume") else null, 0.0, 1.0)
		sound_fx_volume = (float(sfx_decoded.value) if sfx_decoded.ok else GameTuning.DEFAULT_SFX_VOLUME)
		var music_decoded: ConfigValueResult = ConfigPayloadSchema.decode_float(sd["music_volume"] if sd.has("music_volume") else null, 0.0, 1.0)
		music_volume = (float(music_decoded.value) if music_decoded.ok else GameTuning.DEFAULT_MUSIC_VOLUME)
		var stun_decoded: ConfigValueResult = ConfigPayloadSchema.decode_bool(sd["stun_enabled_global"] if sd.has("stun_enabled_global") else null)
		stun_enabled_global = bool(stun_decoded.value) if stun_decoded.ok else true
		return
	# Legacy migration: read user://save.cfg once, then persist into the JSON.
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	high_score = maxi(0, int(cfg.get_value("pango", "high_score", 0)))
	sound_fx_volume = clampf(float(cfg.get_value("pango", "sound_fx_volume", GameTuning.DEFAULT_SFX_VOLUME)), 0.0, 1.0)
	music_volume = clampf(float(cfg.get_value("pango", "music_volume", GameTuning.LEGACY_MUSIC_FALLBACK_VOLUME)), 0.0, 1.0)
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
	var data: Dictionary = result.payload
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
			var candidate: Variant = arr
			if arr is Dictionary and (arr as Dictionary).has("events"):
				candidate = (arr as Dictionary)["events"]
			if candidate is Array:
				var key_dicts: Array[Dictionary] = ConfigPayloadSchema.valid_key_dicts(candidate)
				if ConfigPayloadSchema.has_valid_keyboard_entries(candidate):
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
	# Atomic keyboard replacement: only erase existing keyboard events when
	# at least one validated saved entry exists; joypad events are preserved.
	var cleaned: Array[Dictionary] = ConfigPayloadSchema.valid_key_dicts(key_dicts)
	if cleaned.is_empty():
		return
	var events: Array = []
	for entry in cleaned:
		events.append(InputBindingService.key_event_from_dict(entry))
	InputBindingService.replace_keyboard_events(action_name, events)


static func _key_event_pk_kc(pk: int, kc: int) -> InputEventKey:
	var e := InputEventKey.new()
	e.device = -1
	e.physical_keycode = pk as Key
	e.keycode = kc as Key
	return e


## Rebinds keyboard key for an action while keeping gamepad bindings intact.
## Invalid keys are rejected by InputBindingService without touching InputMap;
## use InputBindingService.try_rebind_action_key when the result matters.
func rebind_action_key(action_name: String, ke: InputEventKey) -> void:
	InputBindingService.try_rebind_action_key(action_name, ke)


func try_rebind_action_key(action_name: String, ke: InputEventKey) -> bool:
	return InputBindingService.try_rebind_action_key(action_name, ke)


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
	return _get_persistence().update_payload(
		func(payload: Dictionary) -> void:
			var existing_kb: Variant = payload["keybindings"] if payload.has("keybindings") else null
			payload["keybindings"] = ConfigPayloadSchema.merge_keybindings(existing_kb, kb)
	)


func reset_keybindings_to_default() -> void:
	for action_name in RE_BINDABLE_ACTIONS:
		if not InputMap.has_action(action_name):
			InputMap.add_action(action_name, 0.35)
		InputMap.action_erase_events(action_name)
		for ev in default_events_for(action_name):
			InputMap.action_add_event(action_name, ev)
	save_keybindings()
