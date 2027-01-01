class_name GridEntityFactory
extends RefCounted

## Constructs and wires Player/Enemy/Block nodes for GridBoard using preloaded
## scene resources, preserving spawn index, z-index, and position ordering.

const PLAYER_SCENE := preload("res://scenes/player.tscn")
const ENEMY_SCENE := preload("res://scenes/enemy.tscn")
const BLOCK_SCENE := preload("res://scenes/block.tscn")

var _entity_context_ref: WeakRef = null


func configure(p_context: BoardEntityContext) -> void:
	_entity_context_ref = weakref(p_context) if p_context != null else null


func entity_context() -> BoardEntityContext:
	if _entity_context_ref == null:
		return null
	return _entity_context_ref.get_ref() as BoardEntityContext


func spawn_block(parent: Node2D, state: MatchState, cell_pos: Vector2i, kind: int, durability: int, is_hatch: bool) -> Block:
	if state.has_block_at(cell_pos) or state.is_wall(cell_pos):
		return null
	var spec: BlockSpec = BlockCatalog.for_config(state.config).spec_for_kind(kind)
	if spec == null:
		return null
	if spec.max_per_level >= 0 and state.count_for_kind(kind) >= spec.max_per_level:
		return null
	var effective_hatch: bool = is_hatch and spec.hatch_capable
	var block_scene: PackedScene = spec.scene if spec.scene != null else BLOCK_SCENE
	var b := block_scene.instantiate() as Block
	parent.add_child(b)
	if entity_context() != null:
		b.setup_context(entity_context(), cell_pos, kind, durability, effective_hatch)
	else:
		b.setup(parent, cell_pos, kind, durability, effective_hatch)
	b.position = (entity_context().common.pos_cells_to_local(b.pos) if entity_context() != null and entity_context().common != null else parent.pos_cells_to_local(b.pos))
	b.z_index = 5
	state.stationary_insert(b)
	state.register_block(kind)
	return b


func spawn_player(parent: Node2D, state: MatchState, spawn_cell: Vector2i, cfg: LevelConfig) -> Player:
	var p := PLAYER_SCENE.instantiate() as Player
	parent.add_child(p)
	if entity_context() != null:
		p.setup_context(entity_context(), spawn_cell, cfg)
	else:
		p.setup(parent, spawn_cell, cfg)
	state.player = p
	return p


func spawn_enemy(parent: Node2D, state: MatchState, spawn_cell: Vector2i, telegraph: float, hatch_blk: Block = null) -> Enemy:
	var e := ENEMY_SCENE.instantiate() as Enemy
	parent.add_child(e)
	e.z_index = 15
	var seed_val := int(state.rng.randi() & 0x7fffffff)
	if entity_context() != null:
		e.setup_context(entity_context(), spawn_cell, state.config, seed_val, state.next_spawn_index(), telegraph, hatch_blk)
	else:
		e.setup(parent, spawn_cell, state.config, seed_val, state.next_spawn_index(), telegraph, hatch_blk)
	e.position = (entity_context().common.pos_cells_to_local(e.pos) if entity_context() != null and entity_context().common != null else parent.pos_cells_to_local(e.pos))
	state.enemies.append(e)
	return e


func retire_node(n: Node) -> void:
	if n == null or not is_instance_valid(n):
		return
	if n.get_parent() != null:
		n.get_parent().remove_child(n)
	n.queue_free()
