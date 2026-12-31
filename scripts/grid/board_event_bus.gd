class_name BoardEventBus
extends RefCounted

## Owns GridBoard's event signals and telemetry emission. GridBoard forwards
## each bus signal to its public compatibility signals in the same order.

signal round_loaded(config: LevelConfig)
signal round_cleared(summary: Dictionary)
signal game_over_triggered
signal player_hit_started(lives_left: int)
signal player_respawned
signal score_event(points: int, reason: String, world_pos: Vector2)
signal combo_achieved(chain: int, points: int, world_pos: Vector2)
signal diamond_bonus(points: int, world_pos: Vector2)
signal enemy_stunned_event(count: int, cell: Vector2i)
signal block_shattered(cell: Vector2i, cause: String)
signal block_slid(cell: Vector2i, dir: Vector2i)
signal board_event(kind: String, data: Dictionary)
signal readout_changed

var services: GameServices = null

func bind_services(p_services: GameServices) -> void:
	services = p_services

func emit_telemetry(kind: String, data: Dictionary) -> void:
	board_event.emit(kind, data)
	if services != null:
		services.log_event(kind, data, "grid_board")

func clear_connections() -> void:
	for sig in get_signal_list():
		var nm: StringName = sig["name"]
		for conn in get_signal_connection_list(nm):
			var cb: Callable = conn["callable"]
			if is_connected(nm, cb):
				disconnect(nm, cb)
