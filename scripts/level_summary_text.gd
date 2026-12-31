class_name LevelSummaryText
extends RefCounted

## Presentation text for LevelConfig rule summaries (keeps UI copy out of data resources).

static func diamond_rule_summary(cfg: LevelConfig) -> String:
	if cfg == null:
		return ""
	match cfg.diamond_behavior:
		LevelConfig.DiamondBehavior.SLIDE_AND_ALIGN_BONUS:
			return "Peck diamonds flying (no slow push). Align %d in a row/col: +%d & stun all!" % [cfg.diamond_align_count, cfg.diamond_align_points]
		LevelConfig.DiamondBehavior.INDESTRUCTIBLE_ANCHORED:
			return "Peck diamonds flying (no slow push). Indestructible, no align bonus."
		LevelConfig.DiamondBehavior.HIGH_VALUE_SHATTER:
			return "Peck diamonds flying (no slow push). Backed peck shatters for +%d!" % cfg.diamond_shatter_points
	return ""

static func block_impact_summary(cfg: LevelConfig) -> String:
	if cfg == null:
		return "STOP"
	match cfg.block_impact_mode:
		LevelConfig.BlockImpactMode.STOP:
			return "Stops at blocks"
		LevelConfig.BlockImpactMode.SHATTER_HIT_AND_STOP:
			return "Breaks far block (opt)"
		LevelConfig.BlockImpactMode.BOTH_SHATTER:
			return "Both break (opt)"
	return "STOP"
