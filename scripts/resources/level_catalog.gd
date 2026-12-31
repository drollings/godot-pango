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

## Endless baseline: continuity anchor derived from the round-14 handcrafted
## spec. Endless rounds continue from these values (no difficulty cliff at the
## handcrafted/endless boundary); bounded increments thereafter.
const ENDLESS_BASELINE_ROUND := 14
const ENDLESS_PLAYER_SPEED := 8.7
const ENDLESS_SLIDE_SPEED := 28.0
const ENDLESS_SLIDE_SPEED_MAX := 30.0
const ENDLESS_ENEMY_SPEED := 5.6
const ENDLESS_COMBO_TABLE: Array[int] = [850, 1800, 3600, 7200, 14400]
const ENDLESS_ALIGN_POINTS := 10000
const ENDLESS_PAR_TIME := 140.0
const ENDLESS_INITIAL_ENEMIES := 6
const ENDLESS_MAX_ACTIVE := 7
const ENDLESS_CHASE_TURN_BIAS := 0.86
const ENDLESS_CHASE_DURATION := 5.5
const ENDLESS_DURABILITY := 2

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
		ENDLESS_INITIAL_ENEMIES,  ## Enough distinct E spawns for the baseline initial wave.
		MazeBuilder.diamond_spacing_for_round(rn)  ## Higher rounds spread diamonds further apart.
	)

	var names := ["Maze Drift", "Honeycomb Run", "Pillar Labyrinth", "Beeline Gauntlet"]
	var idx := rn - LEVEL_PATHS.size()
	cfg.display_name = "%s %d" % [names[posmod(idx, names.size())], maxi(1, idx)]
	var k := maxi(0, rn - ENDLESS_BASELINE_ROUND)
	cfg.enemy_count = mini(GameConfig.MAX_QUOTA_BEES, 6 + rn)
	cfg.initial_enemies = ENDLESS_INITIAL_ENEMIES
	cfg.max_active_enemies = ENDLESS_MAX_ACTIVE
	# Base reference speeds continue from the round-14 baseline (multiplied by
	# 0.60 + 0.02*(round-1) via get_*_speed()); increments are bounded.
	cfg.enemy_speed = minf(GameConfig.ENEMY_MAX_SPEED_CELLS, ENDLESS_ENEMY_SPEED + GameConfig.ENEMY_SPEED_PER_ROUND * float(k))
	cfg.player_speed = minf(9.2, ENDLESS_PLAYER_SPEED + 0.05 * float(k))
	cfg.slide_speed = minf(ENDLESS_SLIDE_SPEED_MAX, ENDLESS_SLIDE_SPEED + 0.25 * float(k))
	cfg.block_durability = ENDLESS_DURABILITY
	cfg.hatch_interval = maxf(1.8, GameConfig.HATCH_INTERVAL - 0.06 * float(rn))
	cfg.chase_duration = minf(7.0, ENDLESS_CHASE_DURATION + 0.05 * float(k))
	cfg.chase_turn_bias = ENDLESS_CHASE_TURN_BIAS
	cfg.combo_score_table = ENDLESS_COMBO_TABLE.duplicate()
	cfg.diamond_align_points = ENDLESS_ALIGN_POINTS
	cfg.par_time_seconds = ENDLESS_PAR_TIME + minf(40.0, 2.0 * float(k))
	cfg.min_blocks = 10
	cfg.enemy_color_index = -1
	return cfg
