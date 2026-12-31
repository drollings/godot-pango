class_name PlayerDrawModel
extends RefCounted

## Reused per-frame draw inputs for PlayerRenderer (filled by the owner,
## never retained across frames beyond overwrite).

var cell_size: float = 0.0
var dying: bool = false
var invuln_timer: float = 0.0
var death_anim_time: float = 0.0
var walk_phase: float = 0.0
var moving: bool = false
var push_anim_timer: float = 0.0
var has_push_block: bool = false
var peck_anim_timer: float = 0.0
var facing: Vector2i = Vector2i.DOWN
var view_mode: int = 0
var debug_hud: bool = false


func clone() -> PlayerDrawModel:
	var c := PlayerDrawModel.new()
	c.cell_size = cell_size
	c.dying = dying
	c.invuln_timer = invuln_timer
	c.death_anim_time = death_anim_time
	c.walk_phase = walk_phase
	c.moving = moving
	c.push_anim_timer = push_anim_timer
	c.has_push_block = has_push_block
	c.peck_anim_timer = peck_anim_timer
	c.facing = facing
	c.view_mode = view_mode
	c.debug_hud = debug_hud
	return c


func copy_into(target: PlayerDrawModel) -> void:
	target.cell_size = cell_size
	target.dying = dying
	target.invuln_timer = invuln_timer
	target.death_anim_time = death_anim_time
	target.walk_phase = walk_phase
	target.moving = moving
	target.push_anim_timer = push_anim_timer
	target.has_push_block = has_push_block
	target.peck_anim_timer = peck_anim_timer
	target.facing = facing
	target.view_mode = view_mode
	target.debug_hud = debug_hud
