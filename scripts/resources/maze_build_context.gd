class_name MazeBuildContext
extends RefCounted

## Mutable generation state threaded through maze stages (one RNG stream,
## one char grid) so stage extraction cannot perturb draw order.

var options: MazeOptions = null
var width: int = 0
var height: int = 0
var rng: RandomNumberGenerator = null
var g: Array = []
var p_cell: Vector2i = Vector2i.ZERO
var by: int = 0
var bx: int = 0
var chosen_hatch: Array[Vector2i] = []
var placed_d: Array[Vector2i] = []


func _init(p_options: MazeOptions = null) -> void:
	options = p_options
	width = p_options.width if p_options != null else GameTuning.DEFAULT_GRID_WIDTH
	height = p_options.height if p_options != null else GameTuning.DEFAULT_GRID_HEIGHT
	rng = RandomNumberGenerator.new()
	rng.seed = p_options.seed_val if p_options != null else 0
	if p_options != null:
		p_cell = p_options.resolved_player_cell()
		by = p_options.resolved_boulevard_y()
		bx = p_options.resolved_boulevard_x()


func iw0() -> int:
	return 1


func iw1() -> int:
	return width - 2


func ih0() -> int:
	return 1


func ih1() -> int:
	return height - 2
