class_name VisualDirty
extends RefCounted

## Exact branch-relevant dirty predicates for draw models. A frame is
## dirty when any field the renderer actually reads in the current branch
## differs from the last queued model, or when forced. Continuous fields
## are compared only where the renderer reads them (anim_clock/time_left
## per state), so idle patrols skip redraws without quantizing animation.


static func player_should_dirty(cur: PlayerDrawModel, last: PlayerDrawModel, force_flag: bool) -> bool:
	if force_flag or last == null:
		return true
	if cur.cell_size != last.cell_size:
		return true
	if cur.dying != last.dying or cur.invuln_timer != last.invuln_timer:
		return true
	if cur.dying:
		return cur.death_anim_time != last.death_anim_time
	if cur.walk_phase != last.walk_phase or cur.moving != last.moving:
		return true
	if cur.push_anim_timer != last.push_anim_timer or cur.has_push_block != last.has_push_block:
		return true
	if cur.peck_anim_timer != last.peck_anim_timer:
		return true
	if cur.facing != last.facing or cur.view_mode != last.view_mode:
		return true
	return cur.debug_hud != last.debug_hud


static func enemy_should_dirty(cur: EnemyDrawModel, last: EnemyDrawModel, force_flag: bool) -> bool:
	if force_flag or last == null:
		return true
	if cur.cell_size != last.cell_size or cur.dead != last.dead or cur.state != last.state:
		return true
	if cur.body_color != last.body_color or cur.angry != last.angry:
		return true
	if cur.facing != last.facing or cur.view_mode != last.view_mode:
		return true
	if cur.debug_labels != last.debug_labels or cur.debug_label != last.debug_label:
		return true
	var spawning_or_stunned: bool = cur.state == Enemy.State.SPAWNING or cur.state == Enemy.State.STUNNED
	if spawning_or_stunned and cur.time_left != last.time_left:
		return true
	var uses_anim: bool = spawning_or_stunned or cur.state == Enemy.State.CHASE or cur.moving
	if uses_anim and cur.anim_clock != last.anim_clock:
		return true
	return cur.moving and cur.state != Enemy.State.STUNNED and cur.walk_phase != last.walk_phase
