class_name DLogLogPort
extends LogPort

## Concrete log port over the typed DLog script statics. The enabled flag
## is cached here and in DLog, updated from the manager's typed signal.

const DLogScript = preload("res://scripts/dlog.gd")
const ManagerScript = preload("res://scripts/game_manager.gd")

var manager: ManagerScript = null
var _cached_enabled: bool = false


func _init(p_manager: ManagerScript = null) -> void:
	manager = p_manager
	if manager != null:
		_cached_enabled = manager.debug_hud
		DLogScript.set_cached_enabled(_cached_enabled)
		manager.debug_hud_changed.connect(
			func(enabled: bool) -> void:
				_cached_enabled = enabled
				DLogScript.set_cached_enabled(enabled)
		)


func log_event(kind: String, data: Dictionary = {}, source: String = "pango") -> void:
	DLogScript.event(kind, data, source)


func is_log_enabled() -> bool:
	return _cached_enabled
