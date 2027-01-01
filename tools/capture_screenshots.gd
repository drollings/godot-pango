extends SceneTree

## Visual verification tool (run WITHOUT --headless so OpenGL renders real pixels):
##   godot --path . --audio-driver Dummy --rendering-driver opengl3 --script res://tools/capture_screenshots.gd
##
## Saves screenshots to PANGO_SHOT_DIR (default /tmp/opencode/pango_shots).
## Keeps the last rendered scene visible until calling quit(0) directly (never
## tears down to a black window first), silences audio teardown, and enforces a
## 20-second wall-clock watchdog so it can never linger open.

const Bot := preload("res://tools/arcade_bot.gd")
const Harness := preload("res://tools/test_harness.gd")

var _h = Harness.new()
var _main = null
var _step_idx: int = 0
var _frame_in_step: int = 0
var _out_dir: String = "/tmp/opencode/pango_shots"
var _bot = Bot.new(4242)
var _pending_shot: String = ""
var _boot_msec: int = 0
var _quit_issued: bool = false
const WATCHDOG_MS := 20000


func _initialize() -> void:
	_boot_msec = Time.get_ticks_msec()
	var env_dir := OS.get_environment("PANGO_SHOT_DIR")
	if env_dir != "":
		_out_dir = env_dir
	DirAccess.make_dir_recursive_absolute(_out_dir)
	call_deferred("_boot")


func _boot() -> void:
	_h.backup_user_files()

	# Silence audio so headless/CI audio teardown can never hang process exit.
	var sm = root.get_node_or_null("SoundManager")
	if sm != null:
		sm.set("_silent_driver", true)
		sm.call("stop_music")
		sm.call("stop_slide")

	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(1280, 960))
	var gfx = root.get_node_or_null("GraphicsSettings")
	if gfx != null:
		gfx.set("window_mode", 0)
		gfx.set("resolution_x", 1280)
		gfx.set("resolution_y", 960)

	var fx = root.get_node_or_null("EffectManager")
	if fx != null:
		fx.set("manual_drive", true)
		fx.set("effects_enabled", true)

	var gm = root.get_node_or_null("GameManager")
	# Isolate InputMap from live desktop typing during menus.
	_reset_input_map_defaults(gm)

	gm.set("high_score", 128400)
	gm.set("score", 0)

	var main_scene := load("res://scenes/main.tscn") as PackedScene
	_main = main_scene.instantiate()
	root.add_child(_main)
	_main.manual_drive = true
	_main.board.self_driven = false
	_main.ui.set_process(false)
	_isolate_input(_main)

	gm.set("high_score", 128400)
	gm.emit_signal("high_score_changed", 128400)


func _reset_input_map_defaults(gm) -> void:
	for action_name in ["move_up", "move_down", "move_left", "move_right", "action_peck", "pause", "restart"]:
		InputMap.action_erase_events(action_name)
		for ev in gm.call("default_events_for", action_name):
			InputMap.action_add_event(action_name, ev)


func _process(_delta: float) -> bool:
	# Hard wall-clock safety net: never leave a window open beyond WATCHDOG_MS.
	if not _quit_issued and Time.get_ticks_msec() - _boot_msec > WATCHDOG_MS:
		_quit_issued = true
		push_warning("capture_screenshots: watchdog timeout reached, quitting.")
		quit(1)
		return true

	# Capture previous frame's completed normal render (no force_draw, no scene teardown).
	if _pending_shot != "":
		var fname := _pending_shot
		_pending_shot = ""
		var path := _out_dir + "/" + fname
		var img := root.get_texture().get_image()
		var err := img.save_png(path)
		print("Saved ", path, " err=", err, " size=", img.get_size())
		if fname == "08_wall_shake.png" and err == OK:
			# Finished all screenshots — quit immediately with last good frame on screen.
			_finish_and_quit(0)
			return true
		_next_step()
		return false

	if _main == null or not _main.is_inside_tree():
		_quit_issued = true
		quit(1)
		return true
	_isolate_input(_main)

	var dt := 1.0 / 60.0
	_frame_in_step += 1

	match _step_idx:
		0:
			_advance_real(0.04)
			if _frame_in_step >= 4:
				_shot("01_title.png")
		1:
			if _frame_in_step == 1:
				_main.start_new_game()
				_setup_peck_action_scene()
			if _frame_in_step == 2:
				# Peck and advance ~0.09s so Pango's beak jab is fully extended and block flies forward.
				_main.board.player.trigger_virtual_peck(Vector2i.RIGHT)
				for i in range(7):
					_main.step_manual(dt)
					_tick_fx(dt * 0.3)
			if _frame_in_step >= 4:
				_main.board.player.invuln_timer = 0.0
				_shot("02_maze_peck_action.png")
		2:
			# Showcase directional character views (back/front/side profiles) in maze corridors.
			if _frame_in_step == 1:
				_setup_directional_views_scene()
			_advance_real(dt * 0.4)
			if _frame_in_step >= 4:
				_main.board.player.invuln_timer = 0.0
				_shot("03_directional_views.png")
		3:
			if _frame_in_step == 1:
				_setup_diamond_bonus_scene()
			for i in range(2):
				_tick_fx(dt)
				_main.ui._process(dt * 0.2)
			if _frame_in_step >= 5:
				_shot("04_diamond_bonus.png")
		4:
			if _frame_in_step == 1:
				var gm = root.get_node_or_null("GameManager")
				gm.call("toggle_pause")
			_advance_real(dt)
			if _frame_in_step >= 3:
				_shot("05_pause.png")
		5:
			if _frame_in_step == 1:
				var gm = root.get_node_or_null("GameManager")
				gm.call("start_playing")
				gm.set("current_round", 1)
				gm.emit_signal("round_changed", 1)
				var summary := {
					"round": 1,
					"round_name": "Pango Alley",
					"round_time": 42.6,
					"enemies_crushed": 6,
					"quota": 6,
					"crush_points": 3400,
					"diamond_points": 6000,
					"diamond_bonuses": 1,
					"best_chain": 3,
					"blocks_shattered": 12,
					"clear_bonus": 1000,
					"time_bonus": 1800,
					"total_bonus": 2800,
					"score_after_bonus": 128400,
				}
				gm.set("score", 128400)
				gm.emit_signal("score_changed", 128400)
				gm.set("high_score", maxi(int(gm.get("high_score")), 128400))
				gm.emit_signal("high_score_changed", int(gm.get("high_score")))
				gm.call("round_clear", summary)
			_advance_real(0.04)
			if _frame_in_step >= 4:
				_shot("06_round_clear_tally.png")
		6:
			if _frame_in_step == 1:
				var gm = root.get_node_or_null("GameManager")
				gm.set("high_score_at_run_start", 10000)
				gm.set("high_score", 128400)
				gm.emit_signal("high_score_changed", 128400)
				gm.set("current_round", 2)
				gm.set("total_enemies_crushed", 23)
				gm.set("best_chain_run", 3)
				gm.set("diamond_bonuses_run", 1)
				gm.set("lives", 0)
				gm.emit_signal("lives_changed", 0)
				gm.call("game_over")
				# Freeze new-high badge visible bright for deterministic shot.
				if _main.current_overlay != null:
					_main.current_overlay._new_high_label.modulate.a = 1.0
			_advance_real(0.01)
			if _main.current_overlay != null and _main.current_overlay.get("_new_high_label") != null:
				_main.current_overlay._new_high_label.modulate.a = 1.0
			if _frame_in_step >= 4:
				_shot("07_game_over.png")
		7:
			# Wall vibration: player pecks the border WALL directly; wave ripples along
			# the wall ring and every wall-adjacent bee (far corners too) is stunned.
			if _frame_in_step == 1:
				_setup_wall_shake_scene()
			if _frame_in_step == 2:
				_main.board.player.trigger_virtual_peck(Vector2i.LEFT)
				for i in range(9):
					_main.step_manual(dt)
					_tick_fx(dt * 0.3)
			if _frame_in_step >= 4:
				_main.board.player.invuln_timer = 0.0
				_shot("08_wall_shake.png")
		8:
			# Safety fallback (should never be reached because 08 quit).
			_finish_and_quit(0)
			return true
	return false


func _finish_and_quit(code: int) -> void:
	if _quit_issued:
		return
	_quit_issued = true
	_h.restore_user_files()
	var fx = root.get_node_or_null("EffectManager")
	if fx != null:
		fx.call("clear_all")
	# Explicit SceneTree.quit() — clean, immediate exit without black-screen dwell.
	quit(code)


func _next_step() -> void:
	_step_idx += 1
	_frame_in_step = 0


func _shot(filename: String) -> void:
	_pending_shot = filename


func _advance_real(dt: float) -> void:
	var fx = root.get_node_or_null("EffectManager")
	if fx != null:
		fx.call("tick_effects", dt)
	if _main != null and is_instance_valid(_main) and _main.ui != null:
		_main.ui._process(dt)


func _tick_fx(dt: float) -> void:
	_advance_real(dt)


func _isolate_input(n: Node) -> void:
	if n == null or not is_instance_valid(n):
		return
	_set_input_off_recursive(n)


func _set_input_off_recursive(n: Node) -> void:
	n.set_process_input(false)
	n.set_process_unhandled_input(false)
	n.set_process_shortcut_input(false)
	n.set_process_unhandled_key_input(false)
	for ch in n.get_children():
		_set_input_off_recursive(ch)


# ---------------------------------------------------------------------------
# Scene staging helpers (natural gameplay setups on warm maze boards)
# ---------------------------------------------------------------------------


func _remove_block_silent(b: GridBoard, c: Vector2i) -> void:
	if b.blocks.has(c):
		var blk: Block = b.blocks[c]
		b.state.stationary_remove(c)
		if blk != null and is_instance_valid(blk):
			b.state.unregister_block(blk.kind)
			b.state.unmark_visual_active(blk)
			if blk.get_parent() != null:
				blk.get_parent().remove_child(blk)
			blk.queue_free()
	b.navigation.dirty = true
	b.notify_readout_changed()


func _clear_fx() -> void:
	var fx = root.get_node_or_null("EffectManager")
	if fx != null:
		fx.call("clear_all")


func _place_existing_bees(b: GridBoard, positions: Array[Vector2i], facings: Array[Vector2i]) -> void:
	# Bring reinforcement bees into live list using board's real hatch API (keeps quota exact).
	while b.enemies.size() < positions.size() and b.pending_spawn_budget > 0:
		if not b.start_reinforcement_now():
			break
	# Complete any telegraphs on live bees cleanly (repositions onto floor pads).
	for i in range(b.enemies.size()):
		var e: Enemy = b.enemies[i]
		if i < positions.size():
			if e.state == Enemy.State.SPAWNING:
				e.complete_spawn()
			var pc: Vector2i = positions[i]
			_remove_block_silent(b, pc)
			e.cell = pc
			e.from_cell = pc
			e.to_cell = pc
			e.pos = Vector2(pc)
			e.moving = false
			e.move_t = 0.0
			if i < facings.size():
				e.facing = facings[i]
			e.fsm.transition_to(&"patrol")
			e.anim_clock = 0.5
		else:
			# Park remaining bees neatly at far perimeter row 1 out of showcase way.
			var far_c := Vector2i(1 + i, 1)
			_remove_block_silent(b, far_c)
			e.cell = far_c
			e.pos = Vector2(far_c)
			e.moving = false
			e.facing = Vector2i.DOWN
			e.fsm.transition_to(&"patrol")


func _setup_peck_action_scene() -> void:
	var b: GridBoard = _main.board
	# Row y=7 is a straight 1-wide central corridor. Clear any blocks/diamonds on it cleanly.
	for x in range(1, 14):
		_remove_block_silent(b, Vector2i(x, 7))
	# Bees positioned ahead on the lane so pecked block flies toward them.
	_place_existing_bees(b, [Vector2i(10, 7), Vector2i(12, 7), Vector2i(12, 2), Vector2i(1, 1), Vector2i(13, 3)], [Vector2i.LEFT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.DOWN, Vector2i.DOWN])
	# Spawn the coral block to be pecked at (6,7); Pango stands at (5,7).
	b.block_system.spawn_block_at(Vector2i(6, 7), Block.Kind.BLOCK, false)
	b.player.reset_for_spawn(Vector2i(5, 7), 0.0)
	b.player.invuln_timer = 0.0
	b.player.use_virtual_input = true
	b.player.facing = Vector2i.RIGHT
	_clear_fx()
	_main.ui.show_banner("PECK BLOCK!", GamePalette.COLOR_HUD_GOLD, 2.5)


func _setup_directional_views_scene() -> void:
	_main.start_new_game()
	_main.board.player.use_virtual_input = true
	var b: GridBoard = _main.board
	_clear_fx()
	# Row y=7 and column x=7 are straight open corridors in MazeBuilder.
	# Showcase Pango BACK view + bees in FRONT, SIDE (right & left), and BACK views cleanly.
	_remove_block_silent(b, Vector2i(7, 9))
	_place_existing_bees(b, [Vector2i(7, 5), Vector2i(3, 7), Vector2i(11, 7), Vector2i(7, 13), Vector2i(13, 1)], [Vector2i.DOWN, Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP, Vector2i.DOWN])
	# Re-apply exact facings AFTER patrol transition so poses are deterministic.
	b.enemies[0].facing = Vector2i.DOWN
	b.enemies[0].angry = true  # FRONT-view bee showcases the angry brows/frown.
	b.enemies[1].facing = Vector2i.RIGHT
	b.enemies[2].facing = Vector2i.LEFT
	b.enemies[3].facing = Vector2i.UP
	b.player.reset_for_spawn(Vector2i(7, 9), 5.0)
	b.player.facing = Vector2i.UP
	_main.ui._callout_pill.visible = false
	_main.ui._center_callout_label.text = ""
	_main.ui._callout_timer = 0.0
	b.player.invuln_timer = 0.0
	_clear_fx()
	_main.ui.show_banner("PANGO & BEES: BACK / FRONT / SIDE VIEWS", GamePalette.COLOR_HUD_ACCENT, 3.0)


func _setup_diamond_bonus_scene() -> void:
	_main.start_new_game()
	var gm = root.get_node_or_null("GameManager")
	gm.set("current_round", 5)
	gm.emit_signal("round_changed", 5)
	var prep: Variant = _main.call("_preflight_board_round", 5)
	_main.call("_finish_prepared_board", prep, 5)
	_main.ui.refresh_all()
	var b: GridBoard = _main.board
	_clear_fx()
	# Align 3 warm diamond blocks along straight row 7 corridor and award real bonus.
	var dcells := [Vector2i(4, 7), Vector2i(5, 7), Vector2i(6, 7)]
	# Remove every pre-existing diamond first (hard cap: never more than 3 per level).
	for k in b.blocks.keys().duplicate():
		if (b.blocks[k] as Block).kind == Block.Kind.DIAMOND:
			_remove_block_silent(b, k)
	for x in range(3, 12):
		_remove_block_silent(b, Vector2i(x, 7))
	for c in dcells:
		b.block_system.spawn_block_at(c, Block.Kind.DIAMOND, false)
	# Put a couple of stunned bees away from center to show stun-all visual.
	_place_existing_bees(b, [Vector2i(11, 3), Vector2i(2, 11), Vector2i(12, 11), Vector2i(1, 1)], [Vector2i.DOWN, Vector2i.DOWN, Vector2i.DOWN, Vector2i.DOWN])
	var anchor: Block = b.blocks[dcells[0]]
	b.block_system._check_diamond_alignment(anchor)
	_clear_fx()
	_main.board.player.reset_for_spawn(Vector2i(7, 10), 0.0)
	_main.board.player.invuln_timer = 0.0
	_main.board.player.facing = Vector2i.UP


func _setup_wall_shake_scene() -> void:
	_main.start_new_game()
	var b: GridBoard = _main.board
	_clear_fx()
	_remove_block_silent(b, Vector2i(1, 8))
	# Bees next to the kicked LEFT section (both stunned) + one against the RIGHT
	# wall and one in the open center (neither stunned: wrong section / no wall).
	_place_existing_bees(b, [Vector2i(1, 3), Vector2i(1, 13), Vector2i(13, 2), Vector2i(7, 8)], [Vector2i.DOWN, Vector2i.DOWN, Vector2i.DOWN, Vector2i.DOWN])
	b.player.reset_for_spawn(Vector2i(1, 8), 0.0)
	b.player.invuln_timer = 0.0
	b.player.use_virtual_input = true
	b.player.facing = Vector2i.LEFT
	_clear_fx()
	_main.ui.show_banner("PECK THE WALL!", GamePalette.COLOR_HUD_GOLD, 2.5)
