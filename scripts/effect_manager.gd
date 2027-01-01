extends Node

## EffectManager — autoload singleton spawning and ticking vector VFX bursts.
## Autoloads use deterministic RNG so effects never perturb gameplay RNG streams.

signal effect_spawned(effect_name: String, position: Vector2)

@export var max_concurrent_effects: int = 96
var effects_enabled: bool = true
var sim_frozen: bool = false
var manual_drive: bool = false

var _active_effects: Array[EffectNode] = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 987654321


func _process(delta: float) -> void:
	if not manual_drive and not sim_frozen:
		tick_effects(delta)


func tick_effects(delta: float) -> void:
	if _active_effects.is_empty():
		return
	var write_i := 0
	var count := _active_effects.size()
	for i in range(count):
		var e: EffectNode = _active_effects[i]
		if not is_instance_valid(e) or e.get_parent() == null:
			continue
		if not e.tick(delta):
			e.get_parent().remove_child(e)
			e.queue_free()
			continue
		_active_effects[write_i] = e
		write_i += 1
	_active_effects.resize(write_i)


func clear_all() -> void:
	for e in _active_effects:
		if is_instance_valid(e):
			if e.get_parent() != null:
				e.get_parent().remove_child(e)
			e.queue_free()
	_active_effects.clear()


var _world_container_cache: Node = null


func _world_container() -> Node:
	if _world_container_cache != null and is_instance_valid(_world_container_cache):
		return _world_container_cache
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var main_n := (ml as SceneTree).get_first_node_in_group("main")
		if main_n != null:
			var holder := main_n.get_node_or_null("EffectsRoot")
			if holder != null:
				_world_container_cache = holder
				return holder
		return (ml as SceneTree).root
	return null


func _register(effect_name: String, pos: Vector2, e: EffectNode) -> Node2D:
	var container := _world_container()
	if container == null:
		e.free()
		return null
	container.add_child(e)
	e.position = pos
	_active_effects.append(e)
	effect_spawned.emit(effect_name, pos)
	return e


func _compact_effects() -> void:
	var write_i := 0
	var count := _active_effects.size()
	for i in range(count):
		var e: Node = _active_effects[i] as Node
		if is_instance_valid(e) and e.get_parent() != null:
			_active_effects[write_i] = _active_effects[i]
			write_i += 1
	_active_effects.resize(write_i)


func _can_spawn() -> bool:
	if not effects_enabled:
		return false
	_compact_effects()
	return _active_effects.size() < max_concurrent_effects


func spawn_block_shatter(pos: Vector2, big: bool = false) -> void:
	if not _can_spawn():
		return
	var count := 18 if big else 12
	var e := EffectNode.new()
	e.z_index = 40
	e.setup_shards(pos, count, GamePalette.COLOR_BLOCK_SHARD, GamePalette.COLOR_BLOCK_CREAM, 90.0, 260.0, 0.48, _rng, 1.15 if big else 1.0)
	_register("block_shatter", pos, e)
	var ring := EffectNode.new()
	ring.z_index = 39
	ring.setup_ring(pos, 44.0 if big else 32.0, GamePalette.COLOR_EFFECT_BLOCK_RING, 0.28, 3.0)
	_register("block_ring", pos, ring)


func spawn_crush_burst(pos: Vector2, col: Color, chain: int = 1) -> void:
	if not _can_spawn():
		return
	var e := EffectNode.new()
	e.z_index = 41
	e.setup_shards(pos, mini(28, 10 + chain * 4), col, GamePalette.COLOR_GOLD_SHARD, 110.0, 300.0, 0.5, _rng, 1.1)
	_register("crush_burst", pos, e)
	var ring := EffectNode.new()
	ring.z_index = 39
	ring.setup_ring(pos, 38.0 + chain * 8.0, GamePalette.COLOR_GOLD_SHARD, 0.32, 3.5)
	_register("crush_ring", pos, ring)


func spawn_diamond_burst(pos: Vector2) -> void:
	if not _can_spawn():
		return
	var e := EffectNode.new()
	e.z_index = 42
	e.setup_sparkles(pos, 14, GamePalette.COLOR_GOLD_SHARD, 70.0, 0.85, _rng)
	_register("diamond_sparkle", pos, e)
	var ring := EffectNode.new()
	ring.z_index = 39
	ring.setup_ring(pos, 76.0, GamePalette.COLOR_GOLD_SHARD, 0.5, 4.5)
	_register("diamond_ring", pos, ring)


func spawn_telegraph_ring(pos: Vector2, radius: float, col: Color, duration: float) -> void:
	if not _can_spawn():
		return
	var ring := EffectNode.new()
	ring.z_index = 1
	ring.setup_ring(pos, radius, col, duration, 2.5)
	_register("telegraph_ring", pos, ring)


func spawn_sparkle_puff(pos: Vector2, col: Color = Color.WHITE) -> void:
	if not _can_spawn():
		return
	var e := EffectNode.new()
	e.z_index = 38
	e.setup_sparkles(pos, 6, col, 32.0, 0.4, _rng)
	_register("sparkle_puff", pos, e)


func spawn_score_text(world_pos: Vector2, content: String, col: Color, size: int = 21) -> void:
	if not _can_spawn():
		return
	var e := EffectNode.new()
	e.z_index = 50
	e.setup_text(world_pos + Vector2(0, -8), content, col, 1.05, size)
	_register("score_text", world_pos, e)


func active_count() -> int:
	_compact_effects()
	return _active_effects.size()


func _exit_tree() -> void:
	_world_container_cache = null
