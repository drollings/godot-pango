class_name MazeBuilder
extends RefCounted

## Procedural maze generator producing Pango-style mazes of BLOCK walls with
## strictly ONE-CELL-WIDE walkways (like Pango.jpg). Lattice construction
## guarantees no 2x2 open plaza: every 2x2 square contains an (even, even)
## pillar cell that is never carved. Generation stages live in
## MazeGeneratorStages over a MazeBuildContext; this facade keeps the
## legacy static entry points.

const W := GameTuning.DEFAULT_GRID_WIDTH
const H := GameTuning.DEFAULT_GRID_HEIGHT
const BORDER := 1


static func diamond_spacing_for_round(round_num: int) -> int:
	@warning_ignore("integer_division")
	return clampi(2 + maxi(0, round_num - 1) / 2, 2, 8)


static func generate_layout(seed_val: int, style: int = 0, diamond_count: int = 3, hatch_count: int = 4, min_e_marks: int = 5, min_diamond_spacing: int = 2) -> PackedStringArray:
	return generate_with_options(MazeOptions.from_legacy_args(seed_val, style, diamond_count, hatch_count, min_e_marks, min_diamond_spacing))


static func generate_with_options(options: MazeOptions) -> PackedStringArray:
	if options == null:
		push_error("MazeBuilder.generate_with_options: null options")
		return PackedStringArray()
	var validation_error: String = options.validate()
	if validation_error != "":
		push_error("MazeBuilder.generate_with_options: " + validation_error)
		return PackedStringArray()
	var ctx := MazeBuildContext.new(options)
	MazeGeneratorStages.init_grid(ctx)
	MazeGeneratorStages.carve_spanning_tree(ctx)
	MazeGeneratorStages.carve_loops_and_boulevards(ctx)
	MazeGeneratorStages.place_hatches(ctx)
	MazeGeneratorStages.place_diamonds(ctx)
	MazeGeneratorStages.place_player_and_enemy_markers(ctx)
	return MazeGeneratorStages.to_packed_rows(ctx)
