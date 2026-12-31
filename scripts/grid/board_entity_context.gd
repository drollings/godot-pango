class_name BoardEntityContext
extends RefCounted

## Typed command port handed to entities: state/navigation/spawning/common
## plus thin delegates to the board systems that own domain commands.
## Holds no reference from any system back to itself (acyclic).

var state: MatchState = null
var common: BoardCommon = null
var block_system: BlockSystem = null
var combat_system: CombatSystem = null
var navigation: GridNavigation = null
var spawning: GridSpawning = null
var _legacy_board_ref: WeakRef = null
var ai_registry: AIStates = null


func _init(
	p_state: MatchState = null,
	p_common: BoardCommon = null,
	p_block_system: BlockSystem = null,
	p_combat_system: CombatSystem = null,
	p_legacy_board: Node = null,
) -> void:
	state = p_state
	common = p_common
	block_system = p_block_system
	combat_system = p_combat_system
	navigation = p_common.navigation if p_common != null else null
	spawning = p_common.spawning if p_common != null else null
	_legacy_board_ref = weakref(p_legacy_board) if p_legacy_board != null else null
	ai_registry = AIStates.shared()


func legacy_board() -> Node:
	if _legacy_board_ref == null:
		return null
	return _legacy_board_ref.get_ref() as Node


static func coerce(value: Variant) -> BoardEntityContext:
	if value is BoardEntityContext:
		return value as BoardEntityContext
	if value is GridBoard:
		return (value as GridBoard).entity_context
	push_error("BoardEntityContext.coerce: unsupported board value %s" % str(value))
	return null


func peck_block_at(target: Vector2i, dir: Vector2i) -> String:
	return block_system.peck_block_at(target, dir) if block_system != null else "invalid"


func begin_slow_push(b: Block, dir: Vector2i) -> void:
	if block_system != null:
		block_system.begin_slow_push(b, dir)


func finish_slow_push(b: Block, target_cell: Vector2i) -> void:
	if block_system != null:
		block_system.finish_slow_push(b, target_cell)


func can_slow_push_block(target: Vector2i, dir: Vector2i) -> bool:
	return block_system.can_slow_push_block(target, dir) if block_system != null else false


func trigger_wall_vibration(cell: Vector2i) -> int:
	return combat_system.trigger_wall_vibration(cell) if combat_system != null else 0


func shatter_block_at(cell: Vector2i, cause: String = "backed_crush", legacy_award_flag: bool = true) -> bool:
	return block_system.shatter_block_at(cell, cause, legacy_award_flag) if block_system != null else false


func anger_enemy(e: Enemy, cause: String) -> void:
	if combat_system != null:
		combat_system.anger_enemy(e, cause)


func spawn_puff_at_cell(c: Vector2i, col: Color) -> void:
	if common != null:
		common.spawn_puff_at_cell(c, col)
