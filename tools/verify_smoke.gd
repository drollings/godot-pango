extends SceneTree

## Full scene integration smoke test — mirrors reference project's verify_smoke.gd.
## Instantiates scenes/main.tscn (and validates root main.tscn wrapper), drives
## Main via `manual_drive` + `step_manual(dt)` across the complete game loop:
##   Title -> Start -> Active Play (real InputMap actions) -> Pause/Resume ->
##   Round Clear Tally -> Next Round -> Game Over -> Instant Restart -> Title.

const Harness := preload("res://tools/test_harness.gd")
const Bot := preload("res://tools/arcade_bot.gd")

var h = Harness.new()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	h.backup_user_files()
	print("=== VERIFY SMOKE (Full Scene & Loop) ===")

	# Root main.tscn wrapper loads cleanly.
	var root_packed := load("res://main.tscn") as PackedScene
	h.expect(root_packed != null, "Root res://main.tscn loads as PackedScene")
	if root_packed != null:
		var root_inst := root_packed.instantiate()
		h.expect(root_inst != null and root_inst.get_script() != null, "Root main.tscn instantiates Main coordinator")
		root_inst.free()

	var main_scene := load("res://scenes/main.tscn") as PackedScene
	h.expect(main_scene != null, "scenes/main.tscn loads as PackedScene")
	var main = main_scene.instantiate()
	root.add_child(main)
	h.expect(main.is_node_ready(), "Main _ready ran on tree entry without manual hacks")
	main.manual_drive = true
	main.board.self_driven = false

	var gm = root.get_node_or_null("GameManager")
	h.expect(gm != null, "GameManager autoload present")
	h.expect(gm.get("game_state") == &"title", "Starts in GameManager title state")
	h.expect(main.board != null and main.board.config != null, "Attract GridBoard loaded behind title")
	h.expect(main.current_overlay != null and main.overlay_kind == &"title", "TitleScreen overlay shown")
	h.expect(main.get_node_or_null("Camera2D") != null, "Camera2D present on Main")
	h.expect(main.get_node_or_null("EffectsRoot") != null, "EffectsRoot present on Main")
	h.expect(main.ui != null, "HUD UI layer present on Main")

	# --- Start game through TitleScreen keyboard input (`S`) ---
	var ke_s := InputEventKey.new()
	ke_s.keycode = KEY_S
	ke_s.physical_keycode = KEY_S
	ke_s.pressed = true
	main.current_overlay._input(ke_s)

	h.expect(gm.get("game_state") == &"playing", "Pressing S on title starts game -> playing state")
	h.expect(main.current_overlay == null, "TitleScreen overlay closed on start")
	h.expect(gm.get("score") == 0 and int(gm.get("lives")) == GameTuning.STARTING_LIVES and int(gm.get("current_round")) == 1, "Fresh run: score 0, starting lives, round 1")

	# --- Real InputMap action driving Player.poll_input ---
	var b: GridBoard = main.board
	var start_x := float(b.player.pos.x)
	Input.action_press("move_left")
	for i in range(20):
		main.step_manual(1.0 / 60.0)
	Input.action_release("move_left")
	for i in range(20):
		main.step_manual(1.0 / 60.0)
	h.expect(float(b.player.pos.x) < start_x - 0.5, "InputMap 'move_left' moves Pango left (%.2f -> %.2f)" % [start_x, b.player.pos.x])

	# --- Real InputMap peck & slow push: walking into block pushes slowly (no fast slide), peck action launches ---
	var test_bc := Vector2i(-1, -1)
	for k in b.blocks.keys():
		var c: Vector2i = k
		var stand := c - Vector2i.RIGHT
		var beyond := c + Vector2i.RIGHT
		if b.is_walkable_for_player(stand) and b.is_walkable_for_player(beyond) and (b.blocks[c] as Block).kind == Block.Kind.BLOCK and not (b.blocks[c] as Block).hatch_locked:
			test_bc = c
			break
	if test_bc != Vector2i(-1, -1):
		var stand_cell := test_bc - Vector2i.RIGHT
		b.player.reset_for_spawn(stand_cell, 5.0)
		b.player.use_virtual_input = false
		_send_action("move_right", true)
		for i in range(15):
			main.step_manual(1.0 / 60.0)
		h.expect(b.sliding_blocks.is_empty(), "Real input: holding move_right into block does NOT launch/kick it (slow push instead)")
		_send_action("move_right", false)
		for i in range(20):
			main.step_manual(1.0 / 60.0)
		var settled_bc := test_bc if b.has_block_at(test_bc) else (test_bc + Vector2i.RIGHT)
		# A backed block now only cracks (0.70 damage) instead of flying, so pick a
		# block with an open lane beyond it for the flying-peck check.
		if not (b.has_block_at(settled_bc) and b.is_walkable_for_player(settled_bc + Vector2i.RIGHT) and not (b.blocks[settled_bc] as Block).hatch_locked):
			settled_bc = Vector2i(-1, -1)
			for k in b.blocks.keys():
				var c2: Vector2i = k
				if b.is_walkable_for_player(c2 - Vector2i.RIGHT) and b.is_walkable_for_player(c2 + Vector2i.RIGHT) and (b.blocks[c2] as Block).kind == Block.Kind.BLOCK and not (b.blocks[c2] as Block).hatch_locked:
					settled_bc = c2
					break
		h.expect(settled_bc != Vector2i(-1, -1), "Real input: found a block with an open lane for the flying-peck smoke test")
		if settled_bc != Vector2i(-1, -1):
			b.player.reset_for_spawn(settled_bc - Vector2i.RIGHT, 5.0)
			b.player.use_virtual_input = false
			b.player.facing = Vector2i.RIGHT
			_send_action("action_peck", true)
			for i in range(3):
				main.step_manual(1.0 / 60.0)
			_send_action("action_peck", false)
			h.expect(b.sliding_blocks.size() > 0 or not b.has_block_at(settled_bc), "Real input: pressing action_peck (Space) pecks block flying")
	else:
		h.expect(false, "Found a suitable block for kick smoke test")

	# --- Pause / resume via action events ---
	var ev_pause := InputEventAction.new()
	ev_pause.action = &"pause"
	ev_pause.pressed = true
	main._input(ev_pause)
	h.expect(gm.get("game_state") == &"paused" and main.overlay_kind == &"paused", "Pause action opens PauseMenu and enters paused state")
	var t_before := float(b.round_time)
	for i in range(30):
		main.step_manual(1.0 / 60.0)
	h.expect_near(float(b.round_time), t_before, 0.0001, "Simulation time frozen while paused")

	# Resume via a REAL dispatched 'P' key event (reaches both Main._input and
	# PauseMenu._input): must toggle exactly once back to playing.
	var ke_p := InputEventKey.new()
	ke_p.keycode = KEY_P
	ke_p.physical_keycode = KEY_P
	ke_p.pressed = true
	Input.parse_input_event(ke_p)
	Input.flush_buffered_events()
	h.expect(gm.get("game_state") == &"playing" and main.current_overlay == null, "Real P key event resumes from pause exactly once (no double toggle)")
	# Esc also resumes via the same pause action.
	main._input(ev_pause)
	h.expect(gm.get("game_state") == &"paused", "Pause action re-enters pause for Esc-to-title check")
	var ke_esc := InputEventKey.new()
	ke_esc.keycode = KEY_ESCAPE
	ke_esc.physical_keycode = KEY_ESCAPE
	ke_esc.pressed = true
	Input.parse_input_event(ke_esc)
	Input.flush_buffered_events()
	h.expect(gm.get("game_state") == &"title" and main.overlay_kind == &"title", "Real Esc key event quits pause to title (PauseMenu owns Esc; Main must not toggle-resume it)")

	# --- Clear round 1 legitimately with ArcadeBot (fixed deterministic seed candidates) ---
	var cleared_r1 := false
	var bot_seeds := [800]
	for bseed in bot_seeds:
		if gm.get("game_state") == &"level_complete":
			break
		main.start_new_game()
		b = main.board
		b.player.use_virtual_input = true
		var bot = Bot.new(int(bseed))
		bot.reset_for_wave()
		var sim_seconds := 0.0
		var max_seconds := 180.0
		while gm.get("game_state") == &"playing" and sim_seconds < max_seconds:
			bot.drive(b, 1.0 / 60.0)
			main.step_manual(1.0 / 60.0)
			sim_seconds += 1.0 / 60.0
		cleared_r1 = (gm.get("game_state") == &"level_complete")
		print("  [bot round 1 seed %d] cleared=%s in %.2fs sim, score=%d, remaining=%d" % [int(bseed), str(cleared_r1), sim_seconds, int(gm.get("score")), b.enemies_remaining()])
		if cleared_r1:
			break

	h.expect(cleared_r1, "ArcadeBot cleared Round 1 -> level_complete tally state")
	h.expect(gm.get("game_state") == &"level_complete" and main.overlay_kind == &"level_complete" and main.current_overlay != null, "LevelComplete tally overlay shown on round win")
	if main.overlay_kind == &"level_complete" and main.current_overlay != null and main.current_overlay.has_method("_advance_now"):
		var raw_summary: Variant = main.current_overlay.get("summary")
		var summary: Dictionary = raw_summary if raw_summary is Dictionary else {}
		h.expect(summary.get("round", 0) == 1, "Tally summary shows Round 1 stats")
		h.expect(int(summary.get("total_bonus", 0)) > 0, "Tally summary includes round clear + time bonus")

	# --- Advance to Round 2 via the peck action on the Round Clear screen ---
	if main.overlay_kind == &"level_complete" and main.current_overlay != null and main.current_overlay.has_method("_advance_now"):
		var ev_peck_rc := InputEventAction.new()
		ev_peck_rc.action = &"action_peck"
		ev_peck_rc.pressed = true
		Input.parse_input_event(ev_peck_rc)
		Input.flush_buffered_events()
	h.expect(gm.get("game_state") == &"playing" and int(gm.get("current_round")) == 2, "Round tally peck action advances to Round 2 active play")
	h.expect(b != null and is_instance_valid(b), "Main still has valid GridBoard after advancing round")
	h.expect(main.board != null and main.board.config.round_number == 2, "GridBoard reloaded with Round 2 LevelConfig")
	h.expect_near(float(main.board.round_time), 0.0, 0.0001, "Advancing to Round 2 resets the seconds timer to 0")
	b = main.board
	h.expect(int(b.pending_spawn_budget) + b.enemies.size() == b.quota_total, "Round 2 quota loaded cleanly")

	# --- Force Game Over at 0 lives & verify GameOver overlay + restart ---
	if gm.get("game_state") != &"playing":
		main.start_new_game()
	gm.set("lives", 1)
	b.player.invuln_timer = 0.0
	# Place a hostile enemy directly onto player.
	var hostile: Enemy = null
	for e in b.enemies:
		if not e.dead:
			hostile = e
			break
	if hostile != null:
		hostile.complete_spawn()
		hostile.fsm.transition_to(&"patrol")
		hostile.cell = b.player.get_reference_cell()
		hostile.pos = Vector2(b.player.get_reference_cell())
		hostile.moving = false
	var go_steps := 0
	while gm.get("game_state") == &"playing" and go_steps < 1200:
		main.step_manual(1.0 / 60.0)
		go_steps += 1
	h.expect(gm.get("game_state") == &"game_over" and int(gm.get("lives")) == 0, "Losing last life transitions to game_over state")
	h.expect(main.overlay_kind == &"game_over" and main.current_overlay != null, "GameOver overlay shown on game over")
	h.expect_near(float(b.round_time), 0.0, 0.0001, "Game over resets the seconds timer to 0")
	var gm_script_go := load("res://scripts/game_manager.gd") as GDScript
	h.expect(FileAccess.file_exists(str(gm_script_go.call("get_keybindings_config_path"))), "Game over persisted high score to OS config JSON")

	# Instant restart via the peck action (real dispatched event; replaces R/Enter).
	if main.overlay_kind == &"game_over" and main.current_overlay != null:
		var ev_peck := InputEventAction.new()
		ev_peck.action = &"action_peck"
		ev_peck.pressed = true
		Input.parse_input_event(ev_peck)
		Input.flush_buffered_events()
	h.expect(gm.get("game_state") == &"playing" and int(gm.get("score")) == 0 and int(gm.get("current_round")) == 1 and int(gm.get("lives")) == GameTuning.STARTING_LIVES, "GameOver peck action instantly restarts fresh run at Round 1")
	h.expect_near(float(main.board.round_time), 0.0, 0.0001, "Restarting resets the seconds timer to 0")
	h.expect(main.current_overlay == null and main.overlay_kind == &"", "GameOver overlay cleared on restart")

	# Return to title via public API.
	main.return_to_title()
	h.expect(gm.get("game_state") == &"title" and main.overlay_kind == &"title", "return_to_title() restores TitleScreen")

	# Rebinding via the title KEYS menu persists immediately (no Save & Back needed).
	var title_ov = main.current_overlay
	title_ov.set("selected_action", "action_peck")
	var ke_j := InputEventKey.new()
	ke_j.keycode = KEY_J
	ke_j.physical_keycode = KEY_J
	title_ov.call("_assign_key", ke_j)
	var peck_codes: Array = []
	for e in InputMap.action_get_events("action_peck"):
		if e is InputEventKey:
			peck_codes.append(int((e as InputEventKey).physical_keycode))
	h.expect(peck_codes == [74], "Assigning peck to J rebinds it in the InputMap immediately")
	var gm_script_k := load("res://scripts/game_manager.gd") as GDScript
	var parsed_k: Variant = JSON.parse_string(FileAccess.get_file_as_string(str(gm_script_k.call("get_keybindings_config_path"))))
	var peck_file: Array = (((parsed_k as Dictionary).get("keybindings", {}) as Dictionary).get("action_peck", []) as Array) if parsed_k is Dictionary else []
	h.expect(peck_file.size() == 1 and int((peck_file[0] as Dictionary).get("physical_keycode", 0)) == 74, "Assigned peck key persisted to config.json immediately")

	# Screen shake signal wiring sanity check.
	gm.call("request_screen_shake", 8.0)
	h.expect_near(float(main.screen_shake_intensity), 8.0, 0.01, "GameManager.screen_shake_requested drives Main.screen_shake_intensity")
	h.expect(main.ui._life_icons.size() == 8, "HUD lives display supports 8 lives (2 rows x 4 grid)")
	h.expect(main.ui._enemy_icons.size() == 16, "HUD quota display supports max 16 bees")

	h.restore_user_files()
	main.queue_free()
	quit(h.report("VERIFY SMOKE"))


func _send_action(action_name: String, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = action_name
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()
