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

var game_state: String = "title"
var is_paused: bool = false
var screen_shake_intensity: float = 0.0
var manual_drive: bool = false

var current_overlay: Node = null
var overlay_kind: StringName = &""
var loaded_round_num: int = 0

var suppress_next_peck: bool = false  ## Arms one-frame peck suppression after a menu confirm.
var _hit_stop_remaining: float = 0.0
var _shake_phase: float = 0.0
var _flash_layer: CanvasLayer = null
var _flash_rect: ColorRect = null
var _flash_decay: float = 2.0

func configure_services(p_services: GameServices) -> void:
	services = p_services

func _get_services() -> GameServices:
	if services == null:
		services = GameServices.from_tree()
	return services

func _ready() -> void:
	add_to_group("main")
	services = _get_services()
	_setup_nodes()
	_connect_signals()

	_load_board_for_round(1)
	ui.set_board(board)
	ui.set_side_panels_visible(false)
	ui.refresh_all()

	game_state = String(services.get_game_state()) if services.is_game_manager_available() else "title"
	_sync_to_game_state(StringName(game_state))

func _setup_nodes() -> void:
	camera = get_node_or_null("Camera2D") as Camera2D
	if camera == null:
		camera = Camera2D.new()
		camera.name = "Camera2D"
		add_child(camera)
	camera.enabled = true
	camera.position = GameConfig.DESIGN_SIZE * 0.5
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

	if ui.has_method("configure_services"):
		ui.call("configure_services", services)
	if _flash_layer == null:
		_flash_layer = CanvasLayer.new()
		_flash_layer.name = "FlashLayer"
		_flash_layer.layer = 15
		add_child(_flash_layer)
		_flash_rect = ColorRect.new()
		_flash_rect.size = GameConfig.DESIGN_SIZE
		_flash_rect.color = Color(1, 1, 1, 0)
		_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_flash_layer.add_child(_flash_rect)

func _connect_signals() -> void:
	if not services.is_game_manager_available():
		return
	services.connect_game_signal("screen_shake_requested", _on_screen_shake)
	services.connect_game_signal("hit_stop_requested", _on_hit_stop)
	services.connect_game_signal("game_state_changed", _on_game_state_changed)
	services.connect_game_signal("diamond_bonus_awarded", _on_diamond_bonus)

# ---------------------------------------------------------------------------
# Public game flow API (called by overlays, input, and tests)
# ---------------------------------------------------------------------------

func start_new_game() -> void:
	if not services.is_game_manager_available():
		return
	services.reset_game(true)
	_hit_stop_remaining = 0.0
	screen_shake_intensity = 0.0
	_load_board_for_round(1)
	ui.refresh_all()
	ui.set_side_panels_visible(true)
	_clear_overlay()
	suppress_next_peck = true
	services.start_playing()
	# FSM may already be active in playing (instant restart): ensure overlays closed.
	_sync_to_game_state(&"playing")

func advance_to_next_round() -> void:
	if not services.is_game_manager_available() or services.get_game_state() != &"level_complete":
		return
	var next_r := services.next_round()
	_hit_stop_remaining = 0.0
	_load_board_for_round(next_r)
	ui.refresh_all()
	ui.set_side_panels_visible(true)
	_clear_overlay()
	suppress_next_peck = true
	services.start_playing()
	_sync_to_game_state(&"playing")

func return_to_title() -> void:
	if not services.is_game_manager_available():
		return
	services.reset_game(true)
	_hit_stop_remaining = 0.0
	screen_shake_intensity = 0.0
	_load_board_for_round(1)
	ui.refresh_all()
	ui.set_side_panels_visible(false)
	_clear_overlay()
	services.go_to_title()
	_sync_to_game_state(&"title")

func resume_play() -> void:
	if services.is_game_manager_available() and services.get_game_state() == &"paused":
		services.start_playing()

func _load_board_for_round(round_num: int) -> void:
	if board == null or not is_instance_valid(board):
		board = GRID_BOARD_SCENE.instantiate() as GridBoard
		board.name = "GridBoard"
		board.configure_services(services)
		board_root.add_child(board)
		board.self_driven = false
	var cfg := LevelCatalog.get_round_config(round_num)
	board.load_round(cfg)
	board.profile_enabled = services.is_debug_hud() if services != null else false
	loaded_round_num = round_num
	if ui != null:
		ui.set_board(board)

# ---------------------------------------------------------------------------
# Frame stepping (physics-driven normally; test-driven in manual_drive mode)
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if manual_drive:
		return
	step_manual(delta)

func step_manual(delta: float) -> void:
	if not services.is_game_manager_available():
		return
	if services.is_fsm_active():
		services.tick_fsm(delta)

	if board != null and is_instance_valid(board):
		board.profile_enabled = services.is_debug_hud()
	if services.get_game_state() == &"playing" and board != null and is_instance_valid(board):
		if _hit_stop_remaining > 0.0:
			_hit_stop_remaining = maxf(0.0, _hit_stop_remaining - delta)
			services.set_sim_frozen(true)
			return
		services.set_sim_frozen(false)

		if board.player != null and not board.player.use_virtual_input:
			if suppress_next_peck:
				suppress_next_peck = false
				board.player.suppress_peck_until_release()
			board.player.poll_input()
		board.advance_sim(delta)

func _process(delta: float) -> void:
	# Camera micro-shake decay.
	screen_shake_intensity = move_toward(screen_shake_intensity, 0.0, GameConfig.SHAKE_DECAY * delta)
	_shake_phase += delta * 62.0
	if camera != null:
		if screen_shake_intensity > 0.05:
			camera.offset = Vector2(sin(_shake_phase * 1.93), cos(_shake_phase * 2.71)) * screen_shake_intensity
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
		if current_overlay.get("waiting_for_key") == true:
			return

	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.is_echo():
			if ke.keycode == KEY_F9:
				services.toggle_debug_hud()
				if board != null:
					board.profile_enabled = services.is_debug_hud()
				get_viewport().set_input_as_handled()
				return
			elif ke.keycode == KEY_F11:
				services.toggle_fullscreen()
				get_viewport().set_input_as_handled()
				return

	if not services.is_game_manager_available():
		return
	if services.get_game_state() == &"playing":
		if event.is_action_pressed("pause"):
			services.toggle_pause()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("restart"):
			start_new_game()
			get_viewport().set_input_as_handled()
	elif services.get_game_state() == &"paused":
		# Main solely owns the pause RESUME toggle (P / gamepad Start) while paused.
		# PauseMenu must NOT also handle KEY_P: handling it in both places
		# double-toggles within one key press (resume -> playing -> paused again).
		# Esc is reserved for PauseMenu's quit-to-title, so skip it here even
		# though Esc is also bound to the pause action.
		var is_escape := event is InputEventKey and (event as InputEventKey).keycode == KEY_ESCAPE
		if event.is_action_pressed("pause") and not is_escape:
			services.toggle_pause()
			get_viewport().set_input_as_handled()

# ---------------------------------------------------------------------------
# GameManager signal handlers & FSM state sync
# ---------------------------------------------------------------------------

func _on_screen_shake(intensity: float) -> void:
	screen_shake_intensity = maxf(screen_shake_intensity, minf(intensity, GameConfig.SHAKE_MAX_OFFSET * 1.5))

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
			_ensure_overlay(&"paused", PAUSE_MENU_SCENE, Callable(), {
				"resume_game": resume_play,
				"restart_game": start_new_game,
				"back_to_title": return_to_title,
			})
		&"level_complete":
			ui.set_side_panels_visible(true)
			var payload: Dictionary = services.get_last_round_summary()
			_ensure_overlay(&"level_complete", LEVEL_COMPLETE_SCENE, func(inst: Node):
				inst.set("summary", payload), {
					"next_level": advance_to_next_round,
					"back_to_title": return_to_title,
				})
		&"game_over":
			_ensure_overlay(&"game_over", GAME_OVER_SCENE, Callable(), {
				"restart_game": start_new_game,
				"back_to_title": return_to_title,
			})
		_:
			pass

func _open_title_overlay() -> void:
	_ensure_overlay(&"title", TITLE_SCENE, Callable(), {
		"start_game": start_new_game,
	})

func _ensure_overlay(kind: StringName, scene: PackedScene, setup_cb: Callable, signal_map: Dictionary) -> void:
	if current_overlay != null and is_instance_valid(current_overlay) and overlay_kind == kind:
		return
	_clear_overlay()
	var inst := scene.instantiate()
	if inst.has_method("configure_services"):
		inst.call("configure_services", services)
	if setup_cb.is_valid():
		setup_cb.call(inst)
	add_child(inst)
	current_overlay = inst
	overlay_kind = kind
	for sig_name in signal_map:
		if inst.has_signal(sig_name):
			inst.connect(sig_name, signal_map[sig_name])

func _clear_overlay() -> void:
	if current_overlay != null and is_instance_valid(current_overlay):
		if current_overlay.get_parent() != null:
			current_overlay.get_parent().remove_child(current_overlay)
		current_overlay.queue_free()
	current_overlay = null
	overlay_kind = &""
