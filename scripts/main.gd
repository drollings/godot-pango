extends Node2D

## Main root coordinator (mirrors reference project's main.gd conventions):
## - Owns Camera2D (with micro-shake), GridBoard in BoardRoot, EffectsRoot, HUD UI,
##   and screen overlays driven by GameManager's GameStateMachine.
## - Simulation advances explicitly in deterministic fixed steps via
##   `board.advance_sim(delta)` only while `GameManager.game_state == &"playing"`.
## - `manual_drive = true` lets headless/integration tests call `step_manual(dt)`
##   directly at exact timesteps.

const GRID_BOARD_SCENE := preload("res://scenes/grid_board.tscn")
const TITLE_SCENE := preload("res://scenes/title_screen.tscn")
const GAME_OVER_SCENE := preload("res://scenes/game_over.tscn")
const PAUSE_MENU_SCENE := preload("res://scenes/pause_menu.tscn")
const LEVEL_COMPLETE_SCENE := preload("res://scenes/level_complete.tscn")
const UI_SCRIPT := preload("res://scripts/ui.gd")

var camera: Camera2D
var board_root: Node2D
var effects_root: Node2D
var ui: CanvasLayer
var board: GridBoard = null
var services: GameServices = null
var ports: AppPorts = null
var _fallback_facade: GameServices = null

var game_state: String = "title"
var is_paused: bool = false
var screen_shake_intensity: float = 0.0
var manual_drive: bool = false

var current_overlay: Node = null
var overlay_kind: StringName = &""
var loaded_round_num: int = 0

var suppress_next_peck: bool = false  ## Arms one-frame peck suppression after a menu confirm.
var level_provider: Callable = Callable()  ## Optional test/extension seam; empty uses LevelCatalog.


class PreparedFlowRound:
	extends RefCounted
	var cfg: LevelConfig = null
	var parsed: LayoutParseResult = null


var _hit_stop_remaining: float = 0.0
var _shake_phase: float = 0.0
var _flash_layer: CanvasLayer = null
var _flash_rect: ColorRect = null
var _flash_decay: float = 2.0


func configure_services(p_services: GameServices) -> void:
	services = p_services
	ports = LegacyGameServicesPorts.wrap(p_services) if p_services != null else null


func configure_ports(p_ports: AppPorts) -> void:
	ports = p_ports
	if p_ports != null:
		services = GameServices.new(p_ports)
		_fallback_facade = services


func _get_services() -> GameServices:
	if services != null:
		return services
	if ports != null:
		if _fallback_facade == null:
			_fallback_facade = GameServices.new(ports)
		services = _fallback_facade
		return services
	return null


func _run_available() -> bool:
	return ports != null and ports.run != null and ports.run.has_run_state()


func _ready() -> void:
	add_to_group("main")
	if ports == null:
		configure_ports(AppPorts.for_tree(get_tree()))
	_setup_nodes()
	_connect_signals()

	_load_board_for_round(1)
	ui.set_side_panels_visible(false)
	ui.refresh_all()

	game_state = String(ports.run.get_game_state()) if _run_available() else "title"
	_sync_to_game_state(StringName(game_state))


func _setup_nodes() -> void:
	camera = get_node_or_null("Camera2D") as Camera2D
	if camera == null:
		camera = Camera2D.new()
		camera.name = "Camera2D"
		add_child(camera)
	camera.enabled = true
	camera.position = GameTuning.DESIGN_SIZE * 0.5
	camera.zoom = Vector2.ONE
	camera.position_smoothing_enabled = false

	board_root = get_node_or_null("BoardRoot") as Node2D
	if board_root == null:
		board_root = Node2D.new()
		board_root.name = "BoardRoot"
		add_child(board_root)

	effects_root = get_node_or_null("EffectsRoot") as Node2D
	if effects_root == null:
		effects_root = Node2D.new()
		effects_root.name = "EffectsRoot"
		add_child(effects_root)

	ui = get_node_or_null("UI") as CanvasLayer
	if ui == null:
		ui = CanvasLayer.new()
		ui.name = "UI"
		ui.set_script(UI_SCRIPT)
		add_child(ui)

	var ui_typed := ui as UI_SCRIPT
	if ui_typed != null:
		ui_typed.configure_services(services)
	if _flash_layer == null:
		_flash_layer = CanvasLayer.new()
		_flash_layer.name = "FlashLayer"
		_flash_layer.layer = 15
		add_child(_flash_layer)
		_flash_rect = ColorRect.new()
		_flash_rect.size = GameTuning.DESIGN_SIZE
		_flash_rect.color = Color(1, 1, 1, 0)
		_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_flash_layer.add_child(_flash_rect)


func _connect_signals() -> void:
	if not _run_available():
		return
	ports.run.screen_shake_requested.connect(_on_screen_shake)
	ports.run.hit_stop_requested.connect(_on_hit_stop)
	ports.run.game_state_changed.connect(_on_game_state_changed)
	ports.run.diamond_bonus_awarded.connect(_on_diamond_bonus)
	ports.run.extra_life_awarded.connect(_on_extra_life_awarded)


func _on_extra_life_awarded(_new_lives: int) -> void:
	if ports != null and ports.audio != null:
		ports.audio.play_sfx(SfxCatalog.Event.EXTRA_LIFE)


# ---------------------------------------------------------------------------
# Public game flow API (called by overlays, input, and tests)
# ---------------------------------------------------------------------------


func start_new_game() -> void:
	if not _run_available():
		return
	var prep: PreparedFlowRound = _preflight_or_record(1)
	if prep.parsed == null or not prep.parsed.is_ok():
		return
	_apply_prepared_start(prep, 1, true, true)
	suppress_next_peck = true
	ports.run.start_playing()
	ui.show_round_ready(1)
	# FSM may already be active in playing (instant restart): ensure overlays closed.
	_sync_to_game_state(&"playing")


func advance_to_next_round() -> void:
	if not _run_available() or ports.run.get_game_state() != &"level_complete":
		return
	var candidate_round: int = ports.run.get_current_round() + 1
	var prep: PreparedFlowRound = _preflight_or_record(candidate_round)
	if prep.parsed == null or not prep.parsed.is_ok():
		return
	var next_r := ports.run.next_round()
	assert(next_r == candidate_round)
	_apply_prepared_start(prep, next_r, true, false)
	suppress_next_peck = true
	ports.run.start_playing()
	ui.show_round_ready(next_r)
	_sync_to_game_state(&"playing")


func return_to_title() -> void:
	if not _run_available():
		return
	var prep: PreparedFlowRound = _preflight_or_record(1)
	if prep.parsed == null or not prep.parsed.is_ok():
		return
	_apply_prepared_start(prep, 1, false, true)
	ports.run.go_to_title()
	_sync_to_game_state(&"title")


func resume_play() -> void:
	if _run_available() and ports.run.get_game_state() == &"paused":
		ports.run.start_playing()


func _level_config_for(round_num: int) -> LevelConfig:
	if level_provider.is_valid():
		return level_provider.call(round_num) as LevelConfig
	return LevelCatalog.get_round_config(round_num)


func _apply_prepared_start(prep: PreparedFlowRound, round_num: int, panels_visible: bool, reset_first: bool) -> void:
	if reset_first:
		ports.run.reset_game(true)
	_hit_stop_remaining = 0.0
	screen_shake_intensity = 0.0
	_finish_prepared_board(prep, round_num)
	ui.refresh_all()
	ui.set_side_panels_visible(panels_visible)
	_clear_overlay()


func _preflight_or_record(round_num: int) -> PreparedFlowRound:
	var prep: PreparedFlowRound = _preflight_board_round(round_num)
	if prep.parsed == null or not prep.parsed.is_ok():
		_record_load_failure(prep)
	return prep


func _preflight_board_round(round_num: int) -> PreparedFlowRound:
	var prep := PreparedFlowRound.new()
	prep.cfg = _level_config_for(round_num)
	if prep.cfg == null:
		prep.parsed = LayoutParseResult.new()
		prep.parsed.status = LayoutParseResult.Status.INVALID
		prep.parsed.error = "level provider returned null config"
	else:
		prep.parsed = prep.cfg.parse_layout_typed()
	return prep


func _ensure_board_node() -> void:
	if board == null or not is_instance_valid(board):
		board = GRID_BOARD_SCENE.instantiate() as GridBoard
		board.name = "GridBoard"
		board.configure_services(services)
		board_root.add_child(board)
		board.self_driven = false


func _record_load_failure(prep: PreparedFlowRound) -> void:
	_ensure_board_node()
	if board != null and prep.cfg != null:
		board.load_round_checked(prep.cfg)
	elif board != null:
		board.load_round_checked(null)


func _finish_prepared_board(prep: PreparedFlowRound, round_num: int) -> bool:
	_ensure_board_node()
	if prep.parsed == null or not prep.parsed.is_ok():
		_record_load_failure(prep)
		return false
	if not board.commit_prepared_round(prep.cfg, prep.parsed):
		return false
	board.profile_enabled = (ports.run.is_debug_hud() if ports != null and ports.run != null else false)
	loaded_round_num = round_num
	if ui != null:
		ui.set_board(board)
	return true


func _try_load_board_for_round(round_num: int) -> bool:
	var prep: PreparedFlowRound = _preflight_board_round(round_num)
	return _finish_prepared_board(prep, round_num)


func _load_board_for_round(round_num: int) -> void:
	_try_load_board_for_round(round_num)


# ---------------------------------------------------------------------------
# Frame stepping (physics-driven normally; test-driven in manual_drive mode)
# ---------------------------------------------------------------------------


func _physics_process(delta: float) -> void:
	if manual_drive:
		return
	step_manual(delta)


func step_manual(delta: float) -> void:
	if not _run_available():
		return
	if ports.run.is_fsm_active():
		ports.run.tick_fsm(delta)

	if board != null and is_instance_valid(board):
		board.profile_enabled = ports.run.is_debug_hud()
	if ports.run.get_game_state() == &"playing" and board != null and is_instance_valid(board):
		if _hit_stop_remaining > 0.0:
			_hit_stop_remaining = maxf(0.0, _hit_stop_remaining - delta)
			ports.effects.set_sim_frozen(true)
			return
		ports.effects.set_sim_frozen(false)

		if board.player != null and not board.player.use_virtual_input:
			if suppress_next_peck:
				suppress_next_peck = false
				board.player.suppress_peck_until_release()
			board.player.poll_input()
		board.advance_sim(delta)


func _process(delta: float) -> void:
	# Camera micro-shake decay.
	screen_shake_intensity = move_toward(screen_shake_intensity, 0.0, GameTuning.SHAKE_DECAY * delta)
	_shake_phase += delta * 62.0
	if camera != null:
		if screen_shake_intensity > 0.05:
			camera.offset = (Vector2(sin(_shake_phase * 1.93), cos(_shake_phase * 2.71)) * screen_shake_intensity)
		else:
			camera.offset = Vector2.ZERO
	if _flash_rect != null and _flash_rect.color.a > 0.0:
		_flash_rect.color.a = move_toward(_flash_rect.color.a, 0.0, _flash_decay * delta)


# ---------------------------------------------------------------------------
# Input routing (menu keys handled by overlays; gameplay keys here)
# ---------------------------------------------------------------------------


func _input(event: InputEvent) -> void:
	# Guard against swallowing key rebind capture on title screen.
	if current_overlay != null and is_instance_valid(current_overlay):
		if (current_overlay as GameOverlay).is_waiting_for_key():
			return

	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.is_echo():
			if ke.keycode == KEY_F9:
				ports.run.toggle_debug_hud()
				if board != null:
					board.profile_enabled = ports.run.is_debug_hud()
				get_viewport().set_input_as_handled()
				return
			if ke.keycode == KEY_F11:
				ports.graphics.toggle_fullscreen()
				get_viewport().set_input_as_handled()
				return

	if not _run_available():
		return
	if ports.run.get_game_state() == &"playing":
		if event.is_action_pressed("pause"):
			ports.run.toggle_pause()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("restart"):
			start_new_game()
			get_viewport().set_input_as_handled()
	elif ports.run.get_game_state() == &"paused":
		# Main solely owns the pause RESUME toggle (P / gamepad Start) while paused.
		# PauseMenu must NOT also handle KEY_P: handling it in both places
		# double-toggles within one key press (resume -> playing -> paused again).
		# Esc is reserved for PauseMenu's quit-to-title, so skip it here even
		# though Esc is also bound to the pause action.
		var is_escape := event is InputEventKey and (event as InputEventKey).keycode == KEY_ESCAPE
		if event.is_action_pressed("pause") and not is_escape:
			ports.run.toggle_pause()
			get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# GameManager signal handlers & FSM state sync
# ---------------------------------------------------------------------------


func _on_screen_shake(intensity: float) -> void:
	screen_shake_intensity = maxf(screen_shake_intensity, minf(intensity, GameTuning.SHAKE_MAX_OFFSET * 1.5))


func _on_hit_stop(duration: float) -> void:
	_hit_stop_remaining = maxf(_hit_stop_remaining, minf(duration, 0.25))


func _on_diamond_bonus(_points: int) -> void:
	if _flash_rect != null:
		_flash_rect.color = Color(1.0, 0.86, 0.3, 0.16)
		_flash_decay = 0.9


func _on_game_state_changed(state_name: StringName) -> void:
	game_state = String(state_name)
	is_paused = (state_name == &"paused")
	_sync_to_game_state(state_name)


func _sync_to_game_state(state_name: StringName) -> void:
	match state_name:
		&"title":
			ui.set_side_panels_visible(false)
			if current_overlay != null and overlay_kind == &"title" and is_instance_valid(current_overlay):
				return
			_open_title_overlay()
		&"playing":
			ui.set_side_panels_visible(true)
			_clear_overlay()
		&"paused":
			ui.set_side_panels_visible(true)
			_ensure_overlay(&"paused", PAUSE_MENU_SCENE, null)
		&"level_complete":
			ui.set_side_panels_visible(true)
			var payload: Dictionary = ports.run.get_last_round_summary()
			_ensure_overlay(&"level_complete", LEVEL_COMPLETE_SCENE, OverlayContext.new(payload))
		&"game_over":
			_ensure_overlay(&"game_over", GAME_OVER_SCENE, null)
		_:
			pass


func _open_title_overlay() -> void:
	_ensure_overlay(&"title", TITLE_SCENE, null)


func _action_callable(action: int) -> Callable:
	match action:
		OverlayBinding.Action.START_GAME:
			return start_new_game
		OverlayBinding.Action.RESUME_GAME:
			return resume_play
		OverlayBinding.Action.RESTART_GAME:
			return start_new_game
		OverlayBinding.Action.NEXT_ROUND:
			return advance_to_next_round
		OverlayBinding.Action.BACK_TO_TITLE:
			return return_to_title
	return Callable()


func _ensure_overlay(kind: StringName, scene: PackedScene, context: OverlayContext = null) -> void:
	if current_overlay != null and is_instance_valid(current_overlay) and overlay_kind == kind:
		return
	_clear_overlay()
	var inst := scene.instantiate()
	var overlay := inst as GameOverlay
	if overlay != null:
		if ports != null:
			overlay.configure_overlay_ports(ports.run, ports.settings, ports.audio, ports.graphics)
		if services != null:
			overlay.configure_services(services)
		if context != null:
			overlay.setup_overlay_context(context)
	add_child(inst)
	current_overlay = inst
	overlay_kind = kind
	if overlay != null:
		for binding in overlay.signal_bindings():
			var cb: Callable = _action_callable(binding.action)
			if cb.is_valid() and inst.has_signal(binding.signal_name):
				inst.connect(binding.signal_name, cb)


func _clear_overlay() -> void:
	if current_overlay != null and is_instance_valid(current_overlay):
		if current_overlay.get_parent() != null:
			current_overlay.get_parent().remove_child(current_overlay)
		current_overlay.queue_free()
	current_overlay = null
	overlay_kind = &""
