class_name BoardEventBus
extends RefCounted

## Owns GridBoard's event signals and telemetry emission through LogPort.

signal round_loaded(config: LevelConfig)
signal round_load_failed(reason: String)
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

var log_port: LogPort = null


func bind_log_port(p_log_port: LogPort) -> void:
	log_port = p_log_port


func emit_telemetry(kind: String, data: Dictionary) -> void:
	board_event.emit(kind, data)
	if log_port != null:
		log_port.log_event(kind, data, "grid_board")
