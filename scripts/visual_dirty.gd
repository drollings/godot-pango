class_name VisualDirty
extends RefCounted

## Exact branch-relevant dirty facade. The draw models own field copying and
## comparison; this class keeps the historical static call sites delegating
## directly to those model owners.


static func player_should_dirty(cur: PlayerDrawModel, last: PlayerDrawModel, force_flag: bool) -> bool:
	if force_flag or last == null:
		return true
	return cur.differs_from(last)


static func enemy_should_dirty(cur: EnemyDrawModel, last: EnemyDrawModel, force_flag: bool) -> bool:
	if force_flag or last == null:
		return true
	return cur.differs_from(last)
