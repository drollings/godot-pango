class_name EnemyDrawModel
extends RefCounted

## Reused per-frame draw inputs for EnemyRenderer (filled by the owner,
## never retained across frames beyond overwrite).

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
	var c := EnemyDrawModel.new()
	c.cell_size = cell_size
	c.dead = dead
	c.state = state
	c.time_left = time_left
	c.telegraph_total = telegraph_total
	c.body_color = body_color
	c.angry = angry
	c.moving = moving
	c.walk_phase = walk_phase
	c.anim_clock = anim_clock
	c.facing = facing
	c.view_mode = view_mode
	c.debug_labels = debug_labels
	c.debug_label = debug_label
	return c


func copy_into(target: EnemyDrawModel) -> void:
	target.cell_size = cell_size
	target.dead = dead
	target.state = state
	target.time_left = time_left
	target.telegraph_total = telegraph_total
	target.body_color = body_color
	target.angry = angry
	target.moving = moving
	target.walk_phase = walk_phase
	target.anim_clock = anim_clock
	target.facing = facing
	target.view_mode = view_mode
	target.debug_labels = debug_labels
	target.debug_label = debug_label
