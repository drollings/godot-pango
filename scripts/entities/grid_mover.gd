class_name GridMover
extends RefCounted

## Shared grid-step kinematics state and pure helpers for Player and Enemy.
## Entities retain their own policy (input buffering, knockback, knockback/dig
## pauses, RNG steering) while this class owns the step fields and transitions.

var cell: Vector2i = Vector2i.ZERO
var from_cell: Vector2i = Vector2i.ZERO
var to_cell: Vector2i = Vector2i.ZERO
var move_t: float = 0.0
var moving: bool = false
var move_dir: Vector2i = Vector2i.ZERO


func reset(cell_pos: Vector2i) -> void:
	cell = cell_pos
	from_cell = cell_pos
	to_cell = cell_pos
	move_t = 0.0
	moving = false
	move_dir = Vector2i.ZERO


func begin_step(dir: Vector2i) -> void:
	from_cell = cell
	to_cell = cell + dir
	move_t = 0.0
	moving = true
	move_dir = dir


func reverse_step() -> void:
	if not moving:
		return
	var old_from := from_cell
	from_cell = to_cell
	to_cell = old_from
	move_t = 1.0 - move_t
	move_dir = -move_dir


func advance_by(amount: float) -> bool:
	if not moving:
		return false
	move_t += amount
	if move_t >= 0.99999:
		finish_to_cell()
		return true
	return false


func finish_to_cell() -> void:
	cell = to_cell
	from_cell = to_cell
	moving = false
	move_t = 0.0
	move_dir = Vector2i.ZERO


func cancel_at(cell_pos: Vector2i) -> void:
	reset(cell_pos)


func remaining() -> float:
	return 1.0 - move_t


func pos_for() -> Vector2:
	if moving:
		return Vector2(from_cell) + Vector2(move_dir) * move_t
	return Vector2(cell)


func reference_cell() -> Vector2i:
	if moving and move_t < 0.5:
		return from_cell
	return to_cell
