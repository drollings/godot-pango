extends CanvasLayer

## HUD — compact top/bottom arcade bars (Pango-style score/round/lives/high layout)
## flanked by clean vector side cards for remaining Sno-Bees, lives, chain combo,
## round info, diamond alignment progress, and contextual banners.

const LEFT_PANEL_ORIGIN := Vector2(20, 84)
const RIGHT_PANEL_ORIGIN := Vector2(1024, 84)

var board: GridBoard = null
var ports: AppPorts = null

var _root: Control
var _score_label: Label
var _high_label: Label
var _round_label: Label
var _lives_label: Label

var _left_panel: Panel
var _right_panel: Panel

var _remaining_count_label: Label
var _enemy_grid: GridContainer
var _enemy_icons: Array[TextureRect] = []
var _lives_row: GridContainer
var _life_icons: Array[TextureRect] = []
var _extra_bar: UIBarWidget = null
var _best_chain_label: Label

var _round_num_big: Label
var _round_name_label: Label
var _speed_segments: Array[ColorRect] = []
var _speed_header_label: Label
var _left_bar_green: ColorRect
var _left_bar_coral: ColorRect
var _diamond_rule_label: Label
var _diamond_section_nodes: Array[Control] = []
var _align_label: Label
var _diamond_pips: Array[TextureRect] = []
var _diamond_gem_icon: TextureRect
var _impact_info_label: Label

var _time_label: Label
var _debug_label: Label = null  ## F9 debug readouts (BFS recomputes, tick usec, accumulator remainder).
var _controls_label: Label
var _bottom_hint_label: Label
var _banner_label: Label
var _callout_pill: Panel
var _center_callout_label: Label

var _banner_timer: float = 0.0
var _callout_timer: float = 0.0
var _last_round_time_int: int = -1
var _last_remaining: int = -1  ## HUD readout caches: only touch labels when values change.
var _last_best_chain_shown: int = -1
var _last_extra_fill: float = -1.0
var _diamond_dirty: bool = true  ## Diamond-run readout recompute gate (signals + block-count key).
var _last_run_len: int = -1
var _last_align_gold: bool = false

const COMBO_TITLES := {
	2: "DOUBLE CRUSH!",
	3: "TRIPLE CRUSH!",
	4: "QUAD CRUSH!",
}


class BoardConnection:
	extends RefCounted
	var signal_obj: Signal
	var callback: Callable

	func _init(p_signal: Signal, p_callback: Callable) -> void:
		signal_obj = p_signal
		callback = p_callback


var _connected_board: GridBoard = null
var _board_connections: Array[BoardConnection] = []


func configure_ports(p_ports: AppPorts) -> void:
	ports = p_ports


func _ensure_ports() -> void:
	if ports == null:
		ports = AppPorts.for_tree(Engine.get_main_loop() as SceneTree)


func _run_port() -> RunStatePort:
	_ensure_ports()
	return ports.run if ports != null else null


func _ready() -> void:
	layer = 10
	_build_hud()
	var run_port := _run_port()
	if run_port != null:
		run_port.score_changed.connect(_on_score_changed)
		run_port.high_score_changed.connect(_on_high_score_changed)
		run_port.lives_changed.connect(_on_lives_changed)
		run_port.round_changed.connect(_on_round_changed)
		run_port.extra_life_awarded.connect(_on_extra_life)
	refresh_all()


func set_board(p_board: GridBoard) -> void:
	if _connected_board == p_board and p_board != null:
		refresh_all()
		return
	_set_board_connections(false)
	_connected_board = p_board
	board = p_board
	if board != null:
		_set_board_connections(true)
		_last_remaining = -1
		_last_best_chain_shown = -1
		_last_extra_fill = -1.0
		_last_run_len = -1
		_diamond_dirty = true
		_last_round_time_int = -1
		_callout_timer = 0.0
		_center_callout_label.text = ""
		if _callout_pill != null:
			_callout_pill.visible = false
	refresh_all()


func _board_connection_pairs(target: GridBoard) -> Array[BoardConnection]:
	var ev := target.events
	return [
		BoardConnection.new(ev.combo_achieved, _on_board_combo),
		BoardConnection.new(ev.diamond_bonus, _on_board_diamond),
		BoardConnection.new(ev.round_cleared, _on_board_round_cleared),
		BoardConnection.new(ev.player_hit_started, _on_board_player_hit),
		BoardConnection.new(ev.block_shattered, _on_board_blocks_changed),
		BoardConnection.new(ev.block_slid, _on_board_blocks_changed),
		BoardConnection.new(ev.readout_changed, _on_board_readout_changed),
	]


func _set_board_connections(connect_it: bool) -> void:
	if _connected_board == null:
		return
	if connect_it:
		_board_connections = _board_connection_pairs(_connected_board)
		for conn in _board_connections:
			if not conn.signal_obj.is_connected(conn.callback):
				conn.signal_obj.connect(conn.callback)
	else:
		for conn in _board_connections:
			if conn.signal_obj.is_connected(conn.callback):
				conn.signal_obj.disconnect(conn.callback)
		_board_connections.clear()


func show_round_ready(round_number: int) -> void:
	_callout_timer = 1.4
	_center_callout_label.text = "ROUND %02d \u2014 READY!" % round_number
	if _callout_pill != null:
		_callout_pill.visible = true


func set_side_panels_visible(v: bool) -> void:
	if _left_panel != null:
		_left_panel.visible = v
	if _right_panel != null:
		_right_panel.visible = v


func _build_hud() -> void:
	_build_top_bar()
	_build_left_panel()
	_build_right_panel()
	_build_bottom_bar()


func _build_top_bar() -> void:
	_root = Control.new()
	_root.name = "HudRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	# --- Top arcade bar (Pango.jpg homage: SCORE / R / L / HIGH in warm yellow) ---
	var top_bg := ColorRect.new()
	top_bg.position = Vector2.ZERO
	top_bg.size = Vector2(GameTuning.DESIGN_SIZE.x, 64)
	top_bg.color = GamePalette.COLOR_UI_TOP_BG
	top_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(top_bg)

	var stripe := ColorRect.new()
	stripe.position = Vector2(0, 61)
	stripe.size = Vector2(GameTuning.DESIGN_SIZE.x, 4)
	stripe.color = GamePalette.COLOR_BORDER_GREEN
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(stripe)

	_score_label = _add_root_label("SCORE:000000", Vector2(26, 12), 28, GamePalette.COLOR_HUD_TEXT)
	_round_label = _add_root_label("R:01", Vector2(516, 12), 28, GamePalette.COLOR_HUD_TEXT)
	_lives_label = _add_root_label("L:3", Vector2(656, 12), 28, GamePalette.COLOR_HUD_TEXT)
	_high_label = _add_root_label("HIGH:000000", Vector2(966, 12), 28, GamePalette.COLOR_HUD_TEXT)


func _build_left_panel() -> void:
	_left_panel = UIKit.make_panel(Rect2(LEFT_PANEL_ORIGIN.x, LEFT_PANEL_ORIGIN.y, 236, 806), GamePalette.COLOR_PANEL_EDGE, GamePalette.COLOR_PANEL_BG)
	_root.add_child(_left_panel)

	_left_bar_green = ColorRect.new()
	_left_bar_green.position = Vector2(3, 18)
	_left_bar_green.size = Vector2(4, 375)
	_left_bar_green.color = GamePalette.COLOR_BORDER_GREEN
	_left_bar_green.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left_panel.add_child(_left_bar_green)
	_left_bar_coral = ColorRect.new()
	_left_bar_coral.position = Vector2(3, 396)
	_left_bar_coral.size = Vector2(4, 375)
	_left_bar_coral.color = GamePalette.COLOR_BLOCK_RED
	_left_bar_coral.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left_panel.add_child(_left_bar_coral)
	_panel_label(_left_panel, "BEES LEFT", Vector2(18, 10), 19, GamePalette.COLOR_HUD_ACCENT, 200)
	_remaining_count_label = _panel_label(_left_panel, "06", Vector2(16, 38), 38, GamePalette.COLOR_HUD_GOLD, 100, 3)
	_panel_label(_left_panel, "QUOTA", Vector2(98, 52), 14, GamePalette.COLOR_HUD_DIM, 100)

	_enemy_grid = GridContainer.new()
	_enemy_grid.columns = 4
	_enemy_grid.position = Vector2(16, 90)
	_enemy_grid.size = Vector2(206, 192)
	_enemy_grid.add_theme_constant_override("h_separation", 10)
	_enemy_grid.add_theme_constant_override("v_separation", 8)
	_enemy_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left_panel.add_child(_enemy_grid)
	for i in range(GameTuning.MAX_QUOTA_BEES):  # max 16 bees (4 rows x 4)
		var bee_icon_rect := UIKit.make_icon_rect("bee_icon", Vector2(42, 42))
		_enemy_grid.add_child(bee_icon_rect)
		_enemy_icons.append(bee_icon_rect)

	_panel_divider(_left_panel, 322)
	_panel_label(_left_panel, "LIVES", Vector2(16, 334), 19, GamePalette.COLOR_HUD_GREEN, 120)
	# Lives grid: up to MAX_LIVES_CAP (8) icons in 2 rows x 4 columns.
	_lives_row = GridContainer.new()
	_lives_row.columns = 4
	_lives_row.position = Vector2(16, 366)
	_lives_row.size = Vector2(206, 92)
	_lives_row.add_theme_constant_override("h_separation", 10)
	_lives_row.add_theme_constant_override("v_separation", 8)
	_lives_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left_panel.add_child(_lives_row)
	for i in range(GameTuning.MAX_LIVES_CAP):
		var life_icon_rect := UIKit.make_icon_rect("pango_icon", Vector2(42, 42))
		_lives_row.add_child(life_icon_rect)
		_life_icons.append(life_icon_rect)

	_panel_label(_left_panel, "NEXT 1UP", Vector2(16, 466), 14, GamePalette.COLOR_HUD_DIM, 140)
	_extra_bar = UIKit.make_bar_widget(Rect2(16, 490, 204, 12), GamePalette.COLOR_UI_EXTRA_BAR_BG)
	_left_panel.add_child(_extra_bar.bg)

	_panel_divider(_left_panel, 526)
	_panel_label(_left_panel, "BEST CHAIN", Vector2(16, 540), 18, GamePalette.COLOR_HUD_GOLD, 204)
	_best_chain_label = _panel_label(_left_panel, "x1", Vector2(16, 570), 40, GamePalette.COLOR_HUD_GOLD, 120, 4)
	_panel_label(_left_panel, "BEST SINGLE SLIDE", Vector2(16, 622), 12, GamePalette.COLOR_HUD_DIM, 204)


func _build_right_panel() -> void:
	_right_panel = UIKit.make_panel(Rect2(RIGHT_PANEL_ORIGIN.x, RIGHT_PANEL_ORIGIN.y, 236, 806), GamePalette.COLOR_PANEL_EDGE, GamePalette.COLOR_PANEL_BG)
	_root.add_child(_right_panel)

	_panel_label(_right_panel, "ROUND", Vector2(16, 10), 19, GamePalette.COLOR_HUD_ACCENT, 120)
	_round_num_big = _panel_label(_right_panel, "01", Vector2(16, 34), 44, GamePalette.COLOR_HUD_GOLD, 110, 3)
	_round_name_label = UIKit.make_wrapped_label("Crystal Alley", Vector2(16, 90), Vector2(204, 54), 17, GamePalette.COLOR_HUD_CREAM)
	_right_panel.add_child(_round_name_label)
	_speed_header_label = _panel_label(_right_panel, "SPEED 60%", Vector2(16, 148), 14, GamePalette.COLOR_HUD_GOLD, 180)
	for i in range(6):
		var seg := ColorRect.new()
		seg.position = Vector2(16 + i * 35, 172)
		seg.size = Vector2(29, 12)
		seg.color = GamePalette.COLOR_UI_SPEED_OFF
		seg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_right_panel.add_child(seg)
		_speed_segments.append(seg)

	_panel_divider(_right_panel, 210)
	_diamond_gem_icon = UIKit.make_icon_rect("diamond_gem", Vector2(40, 40), Vector2(14, 220), true)
	_right_panel.add_child(_diamond_gem_icon)
	_panel_label(_right_panel, "DIAMOND RULE", Vector2(62, 228), 16, GamePalette.COLOR_HUD_GOLD, 166)
	_diamond_rule_label = UIKit.make_wrapped_label("", Vector2(16, 270), Vector2(204, 100), 14, GamePalette.COLOR_HUD_CREAM)
	_right_panel.add_child(_diamond_rule_label)

	_align_label = _panel_label(_right_panel, "LINE: 0 / 3", Vector2(16, 382), 16, GamePalette.COLOR_HUD_GOLD, 204)
	_diamond_section_nodes.append(_align_label)
	for i in range(4):
		var pip := UIKit.make_icon_rect("diamond_gem", Vector2(40, 40), Vector2(18 + i * 48, 410), true)
		_right_panel.add_child(pip)
		_diamond_pips.append(pip)
		_diamond_section_nodes.append(pip)

	_impact_info_label = UIKit.make_wrapped_label("", Vector2(16, 468), Vector2(204, 70), 13, GamePalette.COLOR_HUD_ACCENT)
	_right_panel.add_child(_impact_info_label)

	_panel_divider(_right_panel, 556)
	_panel_label(_right_panel, "CONTROLS", Vector2(16, 568), 18, GamePalette.COLOR_HUD_ACCENT, 204)
	_controls_label = _panel_label(_right_panel, _build_controls_text(), Vector2(16, 600), 13, GamePalette.COLOR_HUD_DIM, 206, 2, 180)


func _build_bottom_bar() -> void:
	_time_label = _add_root_label("TIME 00.0", Vector2(24, 920), 19, GamePalette.COLOR_HUD_ACCENT)
	_debug_label = _add_root_label("", Vector2(24, 892), 13, GamePalette.COLOR_HUD_DIM)
	_debug_label.visible = false
	_bottom_hint_label = _add_root_label(_build_bottom_hint_text(), Vector2(1004, 922), 15, GamePalette.COLOR_HUD_DIM, HORIZONTAL_ALIGNMENT_RIGHT, 256)
	_banner_label = _add_root_label("", Vector2(280, 908), 25, GamePalette.COLOR_HUD_GOLD, HORIZONTAL_ALIGNMENT_CENTER, 720, 4, 44)

	# Compact center top pill for "ROUND XX — READY!" (non-intrusive, clears on first move).
	_callout_pill = UIKit.make_panel(Rect2(390, 92, 500, 48), GamePalette.COLOR_PANEL_EDGE_GOLD, GamePalette.COLOR_UI_CALLOUT_BG, 12)
	_callout_pill.visible = false
	_root.add_child(_callout_pill)
	_center_callout_label = UIKit.make_label("", Vector2(8, 4), 24, GamePalette.COLOR_HUD_GOLD, HORIZONTAL_ALIGNMENT_CENTER, 484, 4, 38)
	_callout_pill.add_child(_center_callout_label)


func _add_root_label(text: String, pos: Vector2, fsize: int, col: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, width: float = 260.0, outline: int = 3, height: float = -1.0) -> Label:
	var l := UIKit.make_label(text, pos, fsize, col, align, width, outline, height)
	_root.add_child(l)
	return l


func _panel_label(parent: Control, text: String, local_pos: Vector2, fsize: int, col: Color, width: float, outline: int = 2, height: float = -1.0) -> Label:
	var l := UIKit.make_label(text, local_pos, fsize, col, HORIZONTAL_ALIGNMENT_LEFT, width, outline, height)
	parent.add_child(l)
	return l


func _panel_divider(parent: Control, local_y: float) -> void:
	var r := ColorRect.new()
	r.position = Vector2(16, local_y)
	r.size = Vector2(204, 2)
	r.color = GamePalette.with_alpha(GamePalette.COLOR_BORDER_GREEN, 0.35)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(r)


func _build_bottom_hint_text() -> String:
	return (
		"%s KICK  •  %s PAUSE"
		% [
			UIKit.action_primary_key_name("action_kick").to_upper(),
			UIKit.action_primary_key_name("pause").to_upper(),
		]
	)


func _build_controls_text() -> String:
	return (
		"MOVE   %s/%s/%s/%s\nKICK   %s\nPUSH   Walk into blocks\nPAUSE  %s\nRESTART %s\nDEBUG  F9"
		% [
			UIKit.action_primary_key_name("move_up"),
			UIKit.action_primary_key_name("move_down"),
			UIKit.action_primary_key_name("move_left"),
			UIKit.action_primary_key_name("move_right"),
			UIKit.action_key_names("action_kick"),
			UIKit.action_key_names("pause"),
			UIKit.action_key_names("restart"),
		]
	)


func refresh_control_hints() -> void:
	if _bottom_hint_label != null:
		_bottom_hint_label.text = _build_bottom_hint_text()
	if _controls_label != null:
		_controls_label.text = _build_controls_text()


func show_banner(text: String, col: Color = GamePalette.COLOR_HUD_GOLD, duration: float = 2.0) -> void:
	if _banner_label == null:
		return
	_banner_label.text = text
	_banner_label.add_theme_color_override("font_color", col)
	_banner_timer = duration


func _exit_tree() -> void:
	if _connected_board != null and is_instance_valid(_connected_board):
		_set_board_connections(false)
	else:
		_board_connections.clear()
	_connected_board = null


func _process(delta: float) -> void:
	if _banner_timer > 0.0:
		_banner_timer = maxf(0.0, _banner_timer - delta)
		if _banner_timer <= 0.0 and _banner_label != null:
			_banner_label.text = ""
	if _callout_timer > 0.0:
		_callout_timer = maxf(0.0, _callout_timer - delta)
		if board != null and is_instance_valid(board) and board.player != null and board.config != null:
			# Clear READY prompt immediately once player moves off their start tile.
			if Vector2(board.player.pos).distance_to(Vector2(board.player_spawn)) > 0.6:
				_callout_timer = 0.0
		if _callout_timer <= 0.0 and _callout_pill != null:
			_callout_pill.visible = false
			_center_callout_label.text = ""
	elif _callout_pill != null and _callout_pill.visible:
		_callout_pill.visible = false
	_update_time_readout()
	if _debug_label != null:
		_update_debug_readout()


func refresh_all() -> void:
	var run_port := _run_port()
	if run_port != null and run_port.has_run_state():
		_on_score_changed(run_port.get_score())
		_on_high_score_changed(run_port.get_high_score())
		_on_lives_changed(run_port.get_lives())
		_on_round_changed(run_port.get_current_round())
	refresh_control_hints()
	_refresh_board_static_info()
	_diamond_dirty = true
	_update_board_readouts()
	_update_extra_bar()
	_update_time_readout()
	_update_debug_readout()


func _refresh_board_static_info() -> void:
	if board == null or not is_instance_valid(board) or board.config == null:
		return
	var cfg := board.config
	_round_name_label.text = cfg.display_name
	_diamond_rule_label.text = LevelSummaryText.diamond_rule_summary(cfg)
	_impact_info_label.text = ("IMPACT:\n" + LevelSummaryText.block_impact_summary(cfg) + ("\nTOUGHNESS: %d" % int(roundi(cfg.get_block_max_damage()))))
	for n in _diamond_section_nodes:
		if is_instance_valid(n):
			n.visible = (cfg.diamond_behavior == LevelConfig.DiamondBehavior.SLIDE_AND_ALIGN_BONUS)
	_diamond_gem_icon.visible = true
	var scale_pct := cfg.get_speed_scale()
	_speed_header_label.text = "SPEED %d%%" % int(roundi(scale_pct * 100.0))
	var lit := clampi(int(roundf(scale_pct / 1.2 * 6.0)), 1, 6)
	for i in range(_speed_segments.size()):
		_speed_segments[i].color = (GamePalette.COLOR_HUD_GOLD.lerp(GamePalette.COLOR_BLOCK_RED, float(i) / 5.0) if i < lit else GamePalette.COLOR_UI_SPEED_DIM)


func _on_board_readout_changed() -> void:
	_diamond_dirty = true
	_update_board_readouts()


func _update_board_readouts() -> void:
	if board == null or not is_instance_valid(board) or board.config == null:
		return
	var rem := board.enemies_remaining()
	if rem != _last_remaining:
		_last_remaining = rem
		_remaining_count_label.text = "%02d" % rem
		for i in range(_enemy_icons.size()):
			_enemy_icons[i].visible = i < rem

	var best_chain := board.get_best_chain()
	if best_chain != _last_best_chain_shown:
		_last_best_chain_shown = best_chain
		_best_chain_label.text = "x%d" % maxi(1, best_chain)

	if board.config.diamond_behavior == LevelConfig.DiamondBehavior.SLIDE_AND_ALIGN_BONUS and _diamond_dirty:
		_diamond_dirty = false
		var run_len := board.get_longest_diamond_run()
		var need := maxi(2, board.config.diamond_align_count)
		if run_len != _last_run_len:
			_last_run_len = run_len
			_align_label.text = "LINE: %d / %d" % [mini(run_len, need), need]
			for i in range(_diamond_pips.size()):
				_diamond_pips[i].visible = i < need
				_diamond_pips[i].modulate = (Color.WHITE if i < mini(run_len, need) else GamePalette.COLOR_UI_PIP_DIM)
		var gold: bool = run_len >= need - 1
		if gold != _last_align_gold:
			_last_align_gold = gold
			_align_label.add_theme_color_override("font_color", GamePalette.COLOR_HUD_GOLD if gold else GamePalette.COLOR_HUD_CREAM)


func _update_extra_bar() -> void:
	var run_port := _run_port()
	if run_port != null and run_port.has_run_state() and _extra_bar != null:
		var prog: float = run_port.get_extra_life_progress()
		var fill: float = _extra_bar.full_width * prog
		if fill != _last_extra_fill:
			_last_extra_fill = fill
			_extra_bar.set_fraction(prog)


func _update_time_readout() -> void:
	if board == null or not is_instance_valid(board) or board.config == null:
		return
	var round_t := board.get_round_time()
	var t_int := int(floor(round_t * 10.0))
	if t_int != _last_round_time_int:
		_last_round_time_int = t_int
		_time_label.text = "TIME %04.1f" % round_t


func _update_debug_readout() -> void:
	if _debug_label == null:
		return
	var run_port := _run_port()
	var dbg: bool = run_port != null and run_port.is_debug_hud()
	_debug_label.visible = dbg
	if dbg and board != null and is_instance_valid(board):
		var stats := board.get_debug_stats()
		_debug_label.text = ("BFSv%d RECOMP %d TICK %dus ACC %.4f" % [int(stats["bfs_version"]), int(stats["bfs_recompute_count"]), int(stats["last_tick_usec"]), float(stats["sim_accum"])])


# ---------------------------------------------------------------------------
# Signal handlers
# ---------------------------------------------------------------------------


func _on_score_changed(new_score: int) -> void:
	if _score_label != null:
		_score_label.text = "SCORE:%06d" % new_score
	_update_extra_bar()


func _on_high_score_changed(new_high: int) -> void:
	if _high_label != null:
		_high_label.text = "HIGH:%06d" % new_high


func _on_lives_changed(new_lives: int) -> void:
	if _lives_label != null:
		_lives_label.text = "L:%d" % new_lives
	for i in range(_life_icons.size()):
		_life_icons[i].visible = i < new_lives
	_update_extra_bar()


func _on_round_changed(new_round: int) -> void:
	if _round_label != null:
		_round_label.text = "R:%02d" % new_round
	if _round_num_big != null:
		_round_num_big.text = "%02d" % new_round


func _on_board_blocks_changed(_cell: Vector2i, _detail: Variant = null) -> void:
	_diamond_dirty = true


func _on_extra_life(_new_lives: int) -> void:
	# Lives icons already update via the lives_changed signal; only banner here.
	show_banner("1UP! EXTRA LIFE", GamePalette.COLOR_HUD_GREEN, 2.4)


func _on_board_combo(chain: int, points: int, _world_pos: Vector2) -> void:
	if chain >= 2:
		var title: String = COMBO_TITLES.get(chain, "MEGA x%d CRUSH!" % chain)
		show_banner("%s  +%d" % [title, points], GamePalette.COLOR_HUD_GOLD, 2.0)


func _on_board_diamond(points: int, _world_pos: Vector2) -> void:
	show_banner("DIAMOND BONUS!  +%d" % points, GamePalette.COLOR_HUD_GOLD, 2.6)


func _on_board_round_cleared(summary: Dictionary) -> void:
	show_banner("ROUND CLEAR!  +%d BONUS" % int(summary.get("total_bonus", 0)), GamePalette.COLOR_HUD_GREEN, 3.0)
	_clear_callout()


func _on_board_player_hit(lives_left: int) -> void:
	if lives_left > 0:
		show_banner("OUCH!  %d %s LEFT" % [lives_left, "LIFE" if lives_left == 1 else "LIVES"], GamePalette.COLOR_HUD_RED, 1.4)
	_clear_callout()


func _clear_callout() -> void:
	_callout_timer = 0.0
	if _center_callout_label != null:
		_center_callout_label.text = ""
	if _callout_pill != null:
		_callout_pill.visible = false
