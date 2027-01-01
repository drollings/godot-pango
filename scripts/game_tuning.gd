class_name GameTuning
extends RefCounted

## Canonical pure tuning, geometry, speed-scaling, and scoring formulas.
## Canonical owner for tuning constants and pure formulas.

# ---------------------------------------------------------------------------
# Arena & viewport geometry
# ---------------------------------------------------------------------------

const DESIGN_SIZE := Vector2(1280.0, 960.0)
const DEFAULT_GRID_WIDTH := 15  ## Includes 1-tile WALL border -> 13x15 playable cells.
const DEFAULT_GRID_HEIGHT := 17  ## Includes 1-tile WALL border -> 13x15 playable cells.
const CELL_SIZE := 48.0
const BOARD_ORIGIN := Vector2(280.0, 80.0)  ## Top-left pixel of cell (0, 0) on canvas.

const FIXED_DT := 1.0 / 120.0
const MAX_SUBSTEPS := 20

# ---------------------------------------------------------------------------
# Directions (clockwise starting UP — stable order for deterministic AI)
# ---------------------------------------------------------------------------

const DIRS: Array[Vector2i] = [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]

# ---------------------------------------------------------------------------
# Player tuning defaults (LevelConfig can override per round)
# ---------------------------------------------------------------------------

const STARTING_LIVES := 3

## Volume policy: single source for volume defaults and stepping behavior.
## (Legacy config-load defaults of 0.35 for music are intentionally preserved
## in GameManager.load_game; these constants govern fresh-install defaults.)
const DEFAULT_SFX_VOLUME := 0.8
const DEFAULT_MUSIC_VOLUME := 0.4
const DEFAULT_MUSIC_FADE := 0.25
const LEGACY_MUSIC_FALLBACK_VOLUME := 0.35
const VOLUME_STEPS: Array[float] = [0.0, 0.2, 0.4, 0.6, 0.8, 1.0]


## Volume mute boundary: exactly zero (after caller clamping) mutes the bus.
static func is_muted_linear(linear: float) -> bool:
	return clampf(linear, 0.0, 1.0) <= 0.0


## Raw damage tolerance for a block kind: scaled kinds tolerate
## maxi(1, block_durability); unscaled kinds tolerate exactly 1.0.
static func block_durability_value(block_durability: int, scales: bool = true) -> float:
	return float(maxi(1, block_durability)) if scales else 1.0


## Pure slow-push lunge curve shared by Player and PlayerRenderer.
static func push_lunge_value(push_anim_timer: float) -> float:
	return sin(push_anim_timer / PUSH_ANIM_DURATION * PI) if push_anim_timer > 0.0 else 0.0


## Next step in the cyclic volume ladder from the nearest step to `cur`.
static func next_volume_step(cur: float) -> float:
	var best_i := 0
	var best_d := 999.0
	for i in range(VOLUME_STEPS.size()):
		var d := absf(VOLUME_STEPS[i] - cur)
		if d < best_d:
			best_d = d
			best_i = i
	return VOLUME_STEPS[(best_i + 1) % VOLUME_STEPS.size()]


const MAX_LIVES_CAP := 8  ## Max lives (HUD shows up to 2 rows x 4 icons).
const MAX_QUOTA_BEES := 16  ## Max bees in a level quota (HUD shows up to 16 bee icons).
const PLAYER_SPEED_CELLS := 7.6
const PECK_COOLDOWN := 0.13
const PUSH_ANIM_DURATION := 0.20
const PECK_ANIM_DURATION := 0.26
const PUSH_SPEED_CELLS := 4.2  ## Base slow-push speed in cells/s (before round speed pacing).
const INPUT_BUFFER_TIME := 0.22
const CORNER_SNAP_CELLS := 0.30
const SPAWN_INVULN_DURATION := 2.6
const DEATH_BOUNCE_DURATION := 0.25  ## Quarter-second up-and-down bounce before the death fade-out begins.
const DEATH_FADE_DURATION := 0.75  ## Post-bounce phase duration (sinking/settle; opacity holds until the tail below).
const DEATH_FADE_TAIL_DURATION := 0.2  ## Only the final 0.2s of the death animation actually fades out.
const RESPAWN_DELAY := DEATH_BOUNCE_DURATION + DEATH_FADE_DURATION  ## Bounce + fade; respawn when the animation completes.
const RESPAWN_STUN_RADIUS := 4.0
const RESPAWN_STUN_DURATION := 2.2
const PLAYER_HIT_RADIUS := 0.66  ## In cell units (center-to-center contact threshold).
const STUNNED_SQUISH_RADIUS := 0.62  ## Player touching a STUNNED bee within this distance squishes it.

# ---------------------------------------------------------------------------
# Global speed pacing (round 1 = 60% of base speed, +2% of base speed per round)
# ---------------------------------------------------------------------------

const INITIAL_SPEED_FACTOR := 0.60
const SPEED_FACTOR_PER_ROUND := 0.02


static func round_speed_scale(round_num: int) -> float:
	return INITIAL_SPEED_FACTOR + SPEED_FACTOR_PER_ROUND * float(maxi(1, round_num) - 1)


## Normalized blocked-peck damage: 0.70 in round 1, -0.02 per round, floored at BLOCKED_PECK_DAMAGE_MIN.
static func blocked_peck_damage_for_round(round_num: int) -> float:
	return maxf(BLOCKED_PECK_DAMAGE_MIN, BLOCKED_PECK_DAMAGE_BASE - BLOCKED_PECK_DAMAGE_PER_ROUND * float(maxi(1, round_num) - 1))


## Normalized chew damage per bite: 0.25 in round 1, +0.05 per round.
static func chew_damage_for_round(round_num: int) -> float:
	return minf(CHEW_DAMAGE_MAX, CHEW_DAMAGE_BASE + CHEW_DAMAGE_PER_ROUND * float(maxi(1, round_num) - 1))


# ---------------------------------------------------------------------------
# Block & slide defaults
# ---------------------------------------------------------------------------

const SLIDE_SPEED_CELLS := 22.0
const SLIDE_HIT_RADIUS := 0.80  ## Point-to-segment sweep radius in cell units.
const CRUSH_STOPS_BLOCK_DEFAULT := false

# ---------------------------------------------------------------------------
# Enemy AI defaults
# ---------------------------------------------------------------------------

const ENEMY_BASE_SPEED_CELLS := 3.3
const ENEMY_SPEED_PER_ROUND := 0.18
const ENEMY_MAX_SPEED_CELLS := 6.5
const ENEMY_CHASE_SPEED_MULT := 1.12
const SPAWN_TELEGRAPH_DURATION := 1.25
const STUN_DURATION := 2.6
const STUN_COOLDOWN := 4.0  ## Post-stun immunity so enemies cannot be perma-stunlocked.
const CHASE_DURATION := 4.0
const PATROL_DURATION_MIN := 2.2
const PATROL_DURATION_MAX := 4.6
const PATROL_STRAIGHT_BIAS := 0.68
const CHASE_TURN_BIAS := 0.80
const AGGRO_RANGE_CELLS := 5.5
const ENEMY_DIG_DELAY := 1.35
const ENEMY_DIG_TELEGRAPH := 0.75
const ENEMY_RELOCATE_TIMEOUT := 10.0
const HATCH_INTERVAL := 3.2
const HATCH_AFTER_CRUSH_DELAY := 0.65
const ROUND_CLEAR_SETTLE_DELAY := 0.45
const ROUND_CLEAR_MAX_WAIT := 1.2

# ---------------------------------------------------------------------------
# Scoring defaults
# ---------------------------------------------------------------------------

const ENEMY_CRUSH_POINTS := 400
const SHATTER_BLOCK_POINTS := 0
const MAX_DIAMOND_BLOCKS_PER_LEVEL := 3  ## Hard cap: never more than 3 diamond blocks in any level.
const DIAMOND_ALIGN_COUNT := 3
const DIAMOND_ALIGN_POINTS := 5000
const DIAMOND_ALIGN_STUN_DURATION := 4.0
const DIAMOND_SHATTER_POINTS := 1000
const ROUND_CLEAR_BASE_BONUS := 1000
const PAR_TIME_SECONDS := 75.0
const TIME_BONUS_PER_SECOND := 50
const EXTRA_LIFE_FIRST_SCORE := 10000
const EXTRA_LIFE_SCORE_STEP := 15000
const AUTO_ADVANCE_TALLY_SECONDS := 0.0  ## >0 auto-advances the tally screen.

# ---------------------------------------------------------------------------
# Game feel / feedback
# ---------------------------------------------------------------------------

const SHAKE_WALL_SHATTER := 4.5
const SHAKE_ENEMY_CRUSH := 3.5
const SHAKE_COMBO_STEP := 2.5
const SHAKE_PLAYER_HIT := 15.0
const SHAKE_DIAMOND := 6.5
const SHAKE_DECAY := 38.0
const SHAKE_MAX_OFFSET := 18.0
const HIT_STOP_PER_EXTRA_KILL := 0.045
const HIT_STOP_MAX := 0.13
const HIT_STOP_REQUEST_CAP := 0.25
const WALL_SHAKE_DURATION := 0.85  ## Seconds the wall wave-shake animation plays after a wall peck.
const BLOCKED_PECK_DAMAGE_BASE := 0.70  ## Normalized damage (0.0-1.0 scale) a blocked-from-flying player peck deals in round 1.
const BLOCKED_PECK_DAMAGE_PER_ROUND := 0.02  ## Player blocked-peck damage lost per round after round 1.
const BLOCKED_PECK_DAMAGE_MIN := 0.20  ## Floor for player blocked-peck damage, keeping late-round break times bounded.
const CHEW_DAMAGE_BASE := 0.25  ## Normalized damage an angry bee deals per chew bite in round 1.
const CHEW_DAMAGE_PER_ROUND := 0.05  ## Bee chew damage gained per round after round 1.
const CHEW_DAMAGE_MAX := 1.0  ## Cap on bee chew damage so late rounds cannot one-shot durable blocks.
const ENEMY_DIG_DAMAGE := 1.0  ## Raw normalized damage dealt by one completed calm-bee dig cycle (durability 1 breaks in one dig, durability 2 in two).
const SLIDE_IMPACT_GRAZE_DAMAGE := 0.30  ## Normalized damage a sliding-block impact deals when crack_blocks_on_impact is on.
const CHEW_COOLDOWN := 0.8  ## Seconds between angry-bee chew bites.
const CHEW_SHORTCUT_MIN_SAVING_CELLS := 4  ## Min BFS cells chewing through a front block must save vs the best open route to the player.
const SQUISH_ANGER_CHANCE := 0.20  ## Chance a squish angers a remaining bee.
const ANGER_NO_PATH_DELAY := 2.0  ## Seconds without a BFS path to the player before a bee angers.
const TIME_ANGER_CHANCE_PER_SECOND := 0.01  ## Flat per-bee chance to anger per second of non-paused level time.
const WALL_KICK_QUOTA_RISK_CHANCE := 0.10  ## Chance a wall kick adds bonus bees to the quota.
const WALL_KICK_BONUS_BEES := 1  ## Bees added to quota/pending when the wall-kick risk hits.
const BEE_MAX_MADNESS := 5  ## Hive madness cap; at max, angry bees turn to face the player and always chew through blocks toward them.
