class_name LevelCatalog
extends RefCounted

## Ordered catalog of handcrafted LevelConfig resources plus deterministic
## maze-based endless round generation for waves beyond the handcrafted list.

const LEVEL_PATHS: Array[String] = [
	"res://data/levels/round_01.tres",
	"res://data/levels/round_02.tres",
	"res://data/levels/round_03.tres",
	"res://data/levels/round_04.tres",
	"res://data/levels/round_05.tres",
	"res://data/levels/round_06.tres",
	"res://data/levels/round_07.tres",
	"res://data/levels/round_08.tres",
	"res://data/levels/round_09.tres",
	"res://data/levels/round_10.tres",
	"res://data/levels/round_11.tres",
	"res://data/levels/round_12.tres",
	"res://data/levels/round_13.tres",
	"res://data/levels/round_14.tres",
]

static func handcrafted_count() -> int:
	return LEVEL_PATHS.size()

static func get_round_config(round_num: int) -> LevelConfig:
	var rn := maxi(1, round_num)
	if rn <= LEVEL_PATHS.size() and ResourceLoader.exists(LEVEL_PATHS[rn - 1]):
		var res := ResourceLoader.load(LEVEL_PATHS[rn - 1]) as LevelConfig
		if res != null:
			var dup := res.duplicate(true) as LevelConfig
			dup.round_number = rn
			return dup
	return generate_endless_config(rn)

## Endless waves: deterministic mazes with 1-cell-wide walkways, scaling counts and
## global speed pacing handled by LevelConfig (60% + 2%/round of base speeds).
static func generate_endless_config(round_num: int) -> LevelConfig:
	var rn := maxi(1, round_num)
	var cfg := LevelConfig.new()
	cfg.round_number = rn
	cfg.seed = 1000 + rn * 37
	cfg.diamond_behavior = LevelConfig.DiamondBehavior.SLIDE_AND_ALIGN_BONUS
	cfg.block_impact_mode = LevelConfig.BlockImpactMode.STOP
	cfg.layout = MazeBuilder.generate_layout(
		rn * 7919 + 101,
		rn % 3,
		3,  ## Exactly 3 diamonds (hard cap per level).
		4,
		5,
		MazeBuilder.diamond_spacing_for_round(rn)  ## Higher rounds spread diamonds further apart.
	)

	var names := ["Maze Drift", "Honeycomb Run", "Pillar Labyrinth", "Beeline Gauntlet"]
	var idx := rn - LEVEL_PATHS.size()
	cfg.display_name = "%s %d" % [names[posmod(idx, names.size())], maxi(1, idx)]
	cfg.enemy_count = mini(GameConfig.MAX_QUOTA_BEES, 6 + rn)
	cfg.initial_enemies = mini(4, 3 + rn / 4)
	cfg.max_active_enemies = mini(7, 3 + (rn + 1) / 2)
	# Base reference speeds (multiplied by 0.60 + 0.02*(round-1) via get_*_speed()).
	cfg.enemy_speed = minf(GameConfig.ENEMY_MAX_SPEED_CELLS, GameConfig.ENEMY_BASE_SPEED_CELLS + float(rn - 1) * GameConfig.ENEMY_SPEED_PER_ROUND)
	cfg.player_speed = minf(9.2, GameConfig.PLAYER_SPEED_CELLS + 0.05 * float(rn - LEVEL_PATHS.size()))
	cfg.slide_speed = GameConfig.SLIDE_SPEED_CELLS
	cfg.block_durability = 2 if (rn % 4 == 1) else 1
	cfg.hatch_interval = maxf(1.8, GameConfig.HATCH_INTERVAL - 0.06 * float(rn))
	cfg.chase_duration = minf(7.0, GameConfig.CHASE_DURATION + 0.2 * float(rn))
	cfg.min_blocks = 10
	cfg.enemy_color_index = -1
	return cfg
