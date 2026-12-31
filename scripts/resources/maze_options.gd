class_name MazeOptions
extends RefCounted

## Typed generation parameters for MazeBuilder. Resolution of -1 sentinel
## defaults reproduces the legacy 15x17 lattice exactly (boulevard 7,7 and
## player cell (7,13)).

var seed_val: int = 0
var style: int = 0
var diamond_count: int = 3
var hatch_count: int = 4
var min_e_marks: int = 5
var min_diamond_spacing: int = 2
var width: int = GameTuning.DEFAULT_GRID_WIDTH
var height: int = GameTuning.DEFAULT_GRID_HEIGHT
var boulevard_x: int = -1
var boulevard_y: int = -1
var player_cell: Vector2i = Vector2i(-1, -1)


static func from_legacy_args(
	p_seed_val: int,
	p_style: int = 0,
	p_diamond_count: int = 3,
	p_hatch_count: int = 4,
	p_min_e_marks: int = 5,
	p_min_diamond_spacing: int = 2,
) -> MazeOptions:
	var opts := MazeOptions.new()
	opts.seed_val = p_seed_val
	opts.style = p_style
	opts.diamond_count = p_diamond_count
	opts.hatch_count = p_hatch_count
	opts.min_e_marks = p_min_e_marks
	opts.min_diamond_spacing = p_min_diamond_spacing
	return opts


static func for_round(round_num: int) -> MazeOptions:
	var rn: int = maxi(1, round_num)
	return from_legacy_args(
		rn * 7919 + 101,
		rn % 3,
		3,
		4,
		6,
		MazeBuilder.diamond_spacing_for_round(rn),
	)


func validate() -> String:
	if width % 2 == 0 or height % 2 == 0:
		return "MazeOptions dimensions must be odd: %dx%d" % [width, height]
	if width < 7 or height < 7:
		return "MazeOptions dimensions must be at least 7: %dx%d" % [width, height]
	if width > LayoutRules.MAX_LAYOUT_DIMENSION or height > LayoutRules.MAX_LAYOUT_DIMENSION:
		return "MazeOptions dimensions exceed cap %d: %dx%d" % [LayoutRules.MAX_LAYOUT_DIMENSION, width, height]
	if hatch_count < 0:
		return "MazeOptions hatch_count must be >= 0"
	if min_e_marks < 0:
		return "MazeOptions min_e_marks must be >= 0"
	return ""


func resolved_boulevard_x() -> int:
	if boulevard_x >= 0:
		return boulevard_x
	@warning_ignore("integer_division")
	var bx: int = int(width / 2)
	if bx % 2 == 0:
		bx -= 1
	return clampi(bx, 1, width - 4)


func resolved_boulevard_y() -> int:
	if boulevard_y >= 0:
		return boulevard_y
	@warning_ignore("integer_division")
	var by: int = int((height - 3) / 2)
	if by % 2 == 0:
		by -= 1
	return clampi(by, 1, height - 4)


func resolved_player_cell() -> Vector2i:
	if player_cell.x >= 0 and player_cell.y >= 0:
		return player_cell
	var bx: int = resolved_boulevard_x()
	var py: int = height - 4
	if py % 2 == 0:
		py -= 1
	return Vector2i(bx, clampi(py, 1, height - 2))
