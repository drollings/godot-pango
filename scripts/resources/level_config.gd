class_name LevelConfig
extends Resource

## Per-round definition and rule tuning resource (data/levels/*.tres).
##
## LAYOUT ASCII LEGEND (full grid including 1-cell WALL border; 15x17 default):
##   '#'  WALL          Indestructible border / maze wall. Outer ring always WALL.
##   '.'  EMPTY         Walkable floor.
##   'X'  BLOCK     Pushable destructible block.
##   'H'  BLOCK     Pushable block that is ALSO a designated hatch spawn.
##                      Reinforcements telegraph inside it, then burst out.
##   'D'  DIAMOND_BLOCK Bonus diamond block. Never spawned touching a WALL or other block
##                      (all 4 orthogonal neighbors must be open floor; enforced by MazeBuilder & tests).
##                      Diamond blocks may never be slow-pushed (peck them flying instead)
##                      and a level never contains more than 3 of them (extra 'D' cells
##                      in a layout parse as plain floor).
##   'P'  EMPTY         Player (Pango) start cell (exactly one recommended).
##   'E'  EMPTY         Preferred initial enemy spawn cell (floor).
##
## If `layout` omits the outer WALL ring (e.g. only 13x15 interior rows are given),
## GridBoard wraps it in a WALL border automatically via parse_layout().

enum BlockImpactMode {
	STOP,  ## Sliding block stops in last free cell; hit block survives.
	SHATTER_HIT_AND_STOP,  ## Optional tuning: hit stationary BLOCK shatters (off in default game).
	BOTH_SHATTER,  ## Both stationary BLOCK and sliding block shatter.
}

enum DiamondBehavior {
	SLIDE_AND_ALIGN_BONUS,  ## Indestructible; peck to send flying (never slow-pushable); align N in a row/column for bonus + stun all.
	INDESTRUCTIBLE_ANCHORED,  ## Legacy mode: indestructible, no align bonus; still peck-flyable in open lanes (never slow-pushable).
	HIGH_VALUE_SHATTER,  ## Bonus block: peck to send flying; backed peck (nowhere to go) shatters for bonus points.
}

@export_group("Identity & Layout")
## Resource schema version; bump with an explicit migration in _migrate_schema().
const SCHEMA_VERSION := 1
@export var schema_version: int = SCHEMA_VERSION
@export var round_number: int = 1
@export var display_name: String = "Crystal Alley"
@warning_ignore("shadowed_global_identifier") @export var seed: int = 1001
@export var grid_width: int = GameTuning.DEFAULT_GRID_WIDTH
@export var grid_height: int = GameTuning.DEFAULT_GRID_HEIGHT
## Optional per-config block capability catalog (not exported; .tres schema unchanged).
var block_catalog: BlockCatalog = null
@export_multiline var layout_text: String = ""
@export var layout: PackedStringArray = PackedStringArray()

@export_group("Enemy Quota & Hatching")
## Total enemies that must be eliminated to clear the wave (active + pending).
@export var enemy_count: int = 6
## Enemies spawned (in telegraph state) immediately when the wave starts.
@export var initial_enemies: int = 3
## Maximum simultaneous enemies on the board (active + currently telegraphing).
@export var max_active_enemies: int = 4
## Additional explicit initial spawn cells (merged with 'E' layout markers).
@export var enemy_spawn_cells: Array[Vector2i] = []
## Additional explicit hatch pad cells (merged with 'H' markers).
@export var hatch_spawn_cells: Array[Vector2i] = []
## Maximum seconds between reinforcement telegraphs when below max_active_enemies.
@export var hatch_interval: float = GameTuning.HATCH_INTERVAL
## Delay after an enemy is crushed before the next reserve starts hatching.
@export var hatch_after_crush_delay: float = GameTuning.HATCH_AFTER_CRUSH_DELAY
## Duration of the hatching telegraph animation before an enemy becomes hostile.
@export var spawn_telegraph_duration: float = GameTuning.SPAWN_TELEGRAPH_DURATION
## Minimum pushable BLOCKs maintained on the board. If the player shatters
## nearly all blocks, spare-block pads regrow fresh blocks so rounds never run out of ammo
## (set 0 to disable for hardcore finite-block play).
@export var min_blocks: int = 8
## Seconds between block-regrowth pulses when below min_blocks.
@export var regrow_interval: float = 3.0

@export_group("Speeds")
## Player walking speed in cells per second (before round speed scale).
@export var player_speed: float = GameTuning.PLAYER_SPEED_CELLS
## Slow push speed when walking into a pushable block (cells/s before round scale).
## Walking into a block pushes it slowly at this speed; pecking sends it flying.
## (Diamond blocks are exempt: they can never be slow-pushed.)
@export var push_speed: float = GameTuning.PUSH_SPEED_CELLS
## Base enemy movement speed in cells per second.
@export var enemy_speed: float = GameTuning.ENEMY_BASE_SPEED_CELLS
## Multiplier applied to enemy_speed while in CHASE state.
@export var enemy_chase_speed_mult: float = GameTuning.ENEMY_CHASE_SPEED_MULT
## Sliding block speed in cells per second.
@export var slide_speed: float = GameTuning.SLIDE_SPEED_CELLS
## Post-spawn and post-respawn invulnerability grace window (seconds).
@export var spawn_invuln_duration: float = GameTuning.SPAWN_INVULN_DURATION

@export_group("Block & Impact Rules")
## Points awarded when the player shatters a block (0 encourages combos).
@export var shatter_block_points: int = GameTuning.SHATTER_BLOCK_POINTS
## Block toughness multiplier: a block tolerates block_durability * 1.0 raw normalized
## damage (damage taken on the block is normalized 0.0-1.0, destroyed at >= 1.0).
## A blocked peck deals 0.70 damage in round 1, -0.02/round (see get_blocked_peck_damage).
@export var block_durability: int = 1
## Resolution when a SLIDING block hits a stationary BLOCK. Default STOP so pecking
## a block into another block NEVER crushes the far block (pecked block halts before it).
@export var block_impact_mode: BlockImpactMode = BlockImpactMode.STOP
## If true, sliding-block impacts deal SLIDE_IMPACT_GRAZE_DAMAGE even in STOP mode.
@export var crack_blocks_on_impact: bool = false
## False (default): a sliding block plows through enemies so one slide can crush 2, 3,
## 4+ enemies for multi-kill combos. True: block halts after first enemy impact.
@export var slide_stops_on_enemy: bool = GameTuning.CRUSH_STOPS_BLOCK_DEFAULT
## If true, a sliding block shatters when it reaches a wall/boundary after sliding.
## Pecking a block with nowhere to go (wall or another block directly behind) always crushes it.
@export var shatter_on_wall_impact: bool = false

@export_group("Vibration Stun")
## Kicking the WALL (pecking it directly, or a block backed against it) stuns
## every bee next to THAT wall section only (classic Pengo wall-vibration
## stun) and that section visibly shakes in an outward wave.
@export var stun_enabled: bool = true
@export var stun_duration: float = GameTuning.STUN_DURATION
## Post-stun immunity window preventing permanent stunlock.
@export var stun_cooldown: float = GameTuning.STUN_COOLDOWN

@export_group("Diamond Block Rules")
@export var diamond_behavior: DiamondBehavior = DiamondBehavior.SLIDE_AND_ALIGN_BONUS
## Number of contiguous diamonds horizontally or vertically for alignment bonus.
@export var diamond_align_count: int = GameTuning.DIAMOND_ALIGN_COUNT
@export var diamond_align_points: int = GameTuning.DIAMOND_ALIGN_POINTS
@export var diamond_align_stun_duration: float = GameTuning.DIAMOND_ALIGN_STUN_DURATION
@export var diamond_shatter_points: int = GameTuning.DIAMOND_SHATTER_POINTS

@export_group("Scoring & Round Bonus")
@export var enemy_crush_points: int = GameTuning.ENEMY_CRUSH_POINTS
## Escalating score table indexed by (crush number in a single slide - 1), clamped
## to the last entry for chains longer than the table.
@export var combo_score_table: Array[int] = [400, 800, 1600, 3200, 6400]
@export var round_clear_base_bonus: int = GameTuning.ROUND_CLEAR_BASE_BONUS
@export var par_time_seconds: float = GameTuning.PAR_TIME_SECONDS
@export var time_bonus_per_second: int = GameTuning.TIME_BONUS_PER_SECOND

@export_group("Enemy AI & Visuals")
@export var chase_duration: float = GameTuning.CHASE_DURATION
@export var patrol_duration_min: float = GameTuning.PATROL_DURATION_MIN
@export var patrol_duration_max: float = GameTuning.PATROL_DURATION_MAX
## Probability of continuing straight at open intersections while patrolling.
@export var patrol_straight_bias: float = GameTuning.PATROL_STRAIGHT_BIAS
## Probability of taking a true shortest-path step toward the player in CHASE.
@export var chase_turn_bias: float = GameTuning.CHASE_TURN_BIAS
@export var aggro_range_cells: float = GameTuning.AGGRO_RANGE_CELLS
## Trapped enemies chew through adjacent BLOCKs so they can never soft-lock.
@export var dig_blocks_when_trapped: bool = true
## Ultimate anti-softlock failsafe: fully walled-off enemies relocate to a reachable pad.
@export var unstuck_timeout: float = GameTuning.ENEMY_RELOCATE_TIMEOUT
## On player respawn, reset surviving enemies back to their spawn positions.
@export var reset_enemies_on_respawn: bool = true
## -1 cycles GamePalette.ENEMY_COLORS by spawn index; >=0 forces one palette color.
@export var enemy_color_index: int = -1


## Global speed multiplier for this round: 60% on round 1, +2% per round thereafter.
func get_speed_scale() -> float:
	return GameTuning.round_speed_scale(round_number)


## Effective movement speeds in cells per second after global round pacing.
func get_player_speed() -> float:
	return player_speed * get_speed_scale()


func get_push_speed() -> float:
	return push_speed * get_speed_scale()


func get_enemy_speed() -> float:
	return enemy_speed * get_speed_scale()


func get_slide_speed() -> float:
	return slide_speed * get_speed_scale()


## Total raw normalized damage a fresh block tolerates (durability 1 = 1.0, 2 = 2.0);
## damage stored on a block is that fraction taken, destroyed at >= 1.0.
func effective_block_catalog() -> BlockCatalog:
	return block_catalog if block_catalog != null else BlockCatalog.shared()


func get_block_max_damage() -> float:
	return GameTuning.block_durability_value(block_durability, true)


## Normalized damage dealt by one player peck that finds the block blocked from flying.
func get_blocked_peck_damage() -> float:
	return GameTuning.blocked_peck_damage_for_round(round_number)


## Normalized damage dealt by one angry-bee chew bite this round.
func get_chew_damage() -> float:
	return GameTuning.chew_damage_for_round(round_number)


func get_combo_points(chain: int) -> int:
	if combo_score_table.is_empty():
		return enemy_crush_points * maxi(1, chain)
	var idx := clampi(chain - 1, 0, combo_score_table.size() - 1)
	return combo_score_table[idx]


func get_diamond_rule_summary() -> String:
	return LevelSummaryText.diamond_rule_summary(self)


func get_block_impact_summary() -> String:
	return LevelSummaryText.block_impact_summary(self)


func get_layout_rows() -> PackedStringArray:
	if layout_text != "":
		var lines := PackedStringArray()
		for raw_line in layout_text.strip_edges().split("\n"):
			var l := raw_line.strip_edges()
			if l != "" and not l.begins_with("# "):
				lines.append(l)
		if lines.size() > 0:
			return lines
	return layout


## Explicit schema migration dispatch, run on every parse (idempotent).
## Files written before schema_version existed default to the current version.
func _migrate_schema() -> bool:
	if schema_version > SCHEMA_VERSION:
		push_error("LevelConfig._migrate_schema: schema_version %d is newer than supported %d (round %d)" % [schema_version, SCHEMA_VERSION, round_number])
		return false
	if schema_version < SCHEMA_VERSION:
		# v1: baseline schema, no field migrations required yet.
		schema_version = SCHEMA_VERSION
	return true


## Parses layout into canonical grid arrays via LevelLayoutParser.
## Always guarantees a solid WALL border. Returns Dictionary with keys:
## width, height, walls (PackedByteArray of 0/1), block_cells, diamond_cells,
## hatch_cells, player_spawn, enemy_spawns.
func parse_layout() -> Dictionary:
	var result := parse_layout_typed()
	if not result.is_ok():
		return {}
	return result.layout.to_dictionary()


func parse_layout_typed() -> LayoutParseResult:
	return LevelLayoutParser.parse(self)
