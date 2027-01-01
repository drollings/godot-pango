class_name PlayerDrawModel
extends RefCounted

## Reused per-frame draw inputs for PlayerRenderer (filled by the owner,
## never retained across frames beyond overwrite).
## Branch-relevant dirty fields (single checklist):
## cell_size; dying/invuln_timer; death_anim_time (dying branch);
## walk_phase/moving (walking); push_anim_timer/has_push_block; kick_anim_timer;
## facing/view_mode; debug_hud. All fields below are copied/snapshotted.

var cell_size: float = 0.0
var dying: bool = false
var invuln_timer: float = 0.0
var death_anim_time: float = 0.0
var walk_phase: float = 0.0
var moving: bool = false
var push_anim_timer: float = 0.0
var has_push_block: bool = false
var kick_anim_timer: float = 0.0
var facing: Vector2i = Vector2i.DOWN
var view_mode: int = 0
var debug_hud: bool = false


func clone() -> PlayerDrawModel:
	var copy := PlayerDrawModel.new()
	copy.copy_from(self)
	return copy


func copy_from(source: PlayerDrawModel) -> void:
	if source == null:
		return
	cell_size = source.cell_size
	dying = source.dying
	invuln_timer = source.invuln_timer
	death_anim_time = source.death_anim_time
	walk_phase = source.walk_phase
	moving = source.moving
	push_anim_timer = source.push_anim_timer
	has_push_block = source.has_push_block
	kick_anim_timer = source.kick_anim_timer
	facing = source.facing
	view_mode = source.view_mode
	debug_hud = source.debug_hud


func copy_into(target: PlayerDrawModel) -> void:
	if target == null:
		return
	target.copy_from(self)


func differs_from(other: PlayerDrawModel) -> bool:
	if other == null:
		return true
	if cell_size != other.cell_size:
		return true
	if dying != other.dying or invuln_timer != other.invuln_timer:
		return true
	if dying:
		return death_anim_time != other.death_anim_time
	if walk_phase != other.walk_phase or moving != other.moving:
		return true
	if push_anim_timer != other.push_anim_timer or has_push_block != other.has_push_block:
		return true
	if kick_anim_timer != other.kick_anim_timer:
		return true
	if facing != other.facing or view_mode != other.view_mode:
		return true
	return debug_hud != other.debug_hud
