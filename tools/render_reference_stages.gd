extends SceneTree

## Deterministic staged board renders for baseline-vs-candidate visual
## comparison. Uses only long-standing public board APIs so the identical
## script runs in both trees. Usage:
##   godot --rendering-driver opengl3 --script res://tools/render_reference_stages.gd -- <outdir>

var _outdir: String = ""
var _viewport: SubViewport = null
var _board: GridBoard = null
var _stage_queue: Array[String] = []
var _stage_index: int = 0
var _ticks_left: int = 0
var _settle_frames: int = 0
var _watchdog_start: int = 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	_outdir = str(args[0]) if args.size() > 0 else "/tmp/opencode/pango_stages"
	_watchdog_start = Time.get_ticks_msec()
	for required in ["initial", "peck", "wall_shake", "wander"]:
		_stage_queue.append(required)
	call_deferred("_setup")


func _setup() -> void:
	DirAccess.make_dir_recursive_absolute(_outdir)
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(720, 816)
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_viewport)
	var scene := load("res://scenes/grid_board.tscn") as PackedScene
	_board = scene.instantiate() as GridBoard
	_viewport.add_child(_board)
	_board.self_driven = false
	_board.effects_enabled = false
	_board.load_round(LevelCatalog.get_round_config(3))
	if _board.player != null:
		_board.player.use_virtual_input = true
		_board.player.invuln_timer = 1000000.0
	_stage_index = 0
	_begin_stage()


func _begin_stage() -> void:
	var stage: String = _stage_queue[_stage_index]
	match stage:
		"initial":
			_ticks_left = 10
		"peck":
			_ticks_left = 40
		"wall_shake":
			_ticks_left = 14
		"wander":
			_ticks_left = 420
		_:
			_ticks_left = 1
	if stage == "peck" and _board.player != null:
		_board.player.set_virtual_held(Vector2i.RIGHT)
		_board.player.trigger_virtual_peck(Vector2i.RIGHT)
	if stage == "wall_shake" and _board.player != null:
		_board.player.set_virtual_held(Vector2i.LEFT)
		_board.player.trigger_virtual_peck(Vector2i.LEFT)


func _process(_delta: float) -> bool:
	if Time.get_ticks_msec() - _watchdog_start > 60000:
		push_error("render_reference_stages watchdog timeout")
		quit(2)
		return true
	if _ticks_left > 0:
		_board.step_ticks(1)
		_ticks_left -= 1
		if _ticks_left == 0:
			_settle_frames = 2
		return false
	if _settle_frames > 0:
		_settle_frames -= 1
		return false
	var stage: String = _stage_queue[_stage_index]
	var img := _viewport.get_texture().get_image()
	var path := _outdir + "/" + stage + ".png"
	img.save_png(path)
	print("STAGE_SAVED ", path, " bytes=", img.get_data().size())
	_stage_index += 1
	if _stage_index >= _stage_queue.size():
		quit(0)
		return true
	_begin_stage()
	return false
