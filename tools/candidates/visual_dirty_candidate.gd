extends RefCounted

## Calibration candidate delegating to the production VisualDirty
## predicates (single implementation, no drift).


static func player_should_dirty(cur: PlayerDrawModel, last: PlayerDrawModel, force_flag: bool) -> bool:
	return VisualDirty.player_should_dirty(cur, last, force_flag)


static func enemy_should_dirty(cur: EnemyDrawModel, last: EnemyDrawModel, force_flag: bool) -> bool:
	return VisualDirty.enemy_should_dirty(cur, last, force_flag)
