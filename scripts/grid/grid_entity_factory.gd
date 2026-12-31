class_name GridEntityFactory
extends RefCounted

## Constructs and wires Player/Enemy/Block nodes for GridBoard using preloaded
## scene resources, preserving spawn index, z-index, and position ordering.

const PLAYER_SCENE := preload("res://scenes/player.tscn")
const ENEMY_SCENE := preload("res://scenes/enemy.tscn")
const BLOCK_SCENE := preload("res://scenes/block.tscn")

func spawn_block(parent, state: MatchState, cell_pos: Vector2i, kind: int, durability: int, is_hatch: bool) -> Block:
	if state.has_block_at(cell_pos) or state.is_wall(cell_pos):
		return null
	if kind == Block.Kind.DIAMOND and state.diamond_count >= GameTuning.MAX_DIAMOND_BLOCKS_PER_LEVEL:
		return null
	var b := BLOCK_SCENE.instantiate() as Block
	parent.add_child(b)
	b.setup(parent, cell_pos, kind, durability, is_hatch)
	b.position = parent.pos_cells_to_local(b.pos)
	b.z_index = 5
	state.blocks[cell_pos] = b
	state.register_block(kind)
	return b

func spawn_player(parent, state: MatchState, spawn_cell: Vector2i, cfg: LevelConfig) -> Player:
	var p := PLAYER_SCENE.instantiate() as Player
	parent.add_child(p)
	p.setup(parent, spawn_cell, cfg)
	state.player = p
	return p

func spawn_enemy(parent, state: MatchState, spawn_cell: Vector2i, telegraph: float, hatch_blk) -> Enemy:
	var e := ENEMY_SCENE.instantiate() as Enemy
	parent.add_child(e)
	e.z_index = 15
	var seed_val := int(state.rng.randi() & 0x7fffffff)
	e.setup(parent, spawn_cell, state.config, seed_val, state.next_spawn_index(), telegraph, hatch_blk)
	e.position = parent.pos_cells_to_local(e.pos)
	state.enemies.append(e)
	return e

func retire_node(n: Node) -> void:
	if n == null or not is_instance_valid(n):
		return
	if n.get_parent() != null:
		n.get_parent().remove_child(n)
	n.queue_free()
