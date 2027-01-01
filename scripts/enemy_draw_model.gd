class_name EnemyDrawModel
extends RefCounted

## Reused per-frame draw inputs for EnemyRenderer (filled by the owner,
## never retained across frames beyond overwrite).
## Branch-relevant dirty fields (single checklist):
## cell_size/dead/state; body_color/angry; facing/view_mode; debug_labels/debug_label;
## time_left (SPAWNING/STUNNED only); anim_clock (SPAWNING/STUNNED/CHASE/moving);
## walk_phase (moving non-stunned only). All fields below are copied/snapshotted.

var cell_size: float = 0.0
var dead: bool = false
var state: int = 0
var time_left: float = 0.0
var telegraph_total: float = 0.0
var body_color: Color = Color.WHITE
var angry: bool = false
var moving: bool = false
var walk_phase: float = 0.0
var anim_clock: float = 0.0
var facing: Vector2i = Vector2i.DOWN
var view_mode: int = 0
var debug_labels: bool = false
var debug_label: String = ""


func clone() -> EnemyDrawModel:
	var copy := EnemyDrawModel.new()
	copy.copy_from(self)
	return copy


func copy_from(source: EnemyDrawModel) -> void:
	if source == null:
		return
	cell_size = source.cell_size
	dead = source.dead
	state = source.state
	time_left = source.time_left
	telegraph_total = source.telegraph_total
	body_color = source.body_color
	angry = source.angry
	moving = source.moving
	walk_phase = source.walk_phase
	anim_clock = source.anim_clock
	facing = source.facing
	view_mode = source.view_mode
	debug_labels = source.debug_labels
	debug_label = source.debug_label


func copy_into(target: EnemyDrawModel) -> void:
	if target == null:
		return
	target.copy_from(self)


func differs_from(other: EnemyDrawModel) -> bool:
	if other == null:
		return true
	if cell_size != other.cell_size or dead != other.dead or state != other.state:
		return true
	if body_color != other.body_color or angry != other.angry:
		return true
	if facing != other.facing or view_mode != other.view_mode:
		return true
	if debug_labels != other.debug_labels or debug_label != other.debug_label:
		return true
	if state != Enemy.State.STUNNED and moving != other.moving:
		return true
	var spawning_or_stunned: bool = state == Enemy.State.SPAWNING or state == Enemy.State.STUNNED
	if spawning_or_stunned and time_left != other.time_left:
		return true
	var uses_anim: bool = spawning_or_stunned or state == Enemy.State.CHASE or moving
	if uses_anim and anim_clock != other.anim_clock:
		return true
	return moving and state != Enemy.State.STUNNED and walk_phase != other.walk_phase
