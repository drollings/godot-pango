extends Node

## Diagnostic logging — prints JSON game events to stdout when debug_hud is on.
## Autoload singleton: DLog. The enabled flag is cached by the composition
## root (see DLogLogPort) so logging never performs a service lookup.

static var _cached_enabled: bool = false


static func set_cached_enabled(value: bool) -> void:
	_cached_enabled = value


static func _enabled() -> bool:
	return _cached_enabled


static func event(kind: String, data: Dictionary = {}, source: String = "pango") -> void:
	if not _enabled():
		return
	var entry: Dictionary = {
		"t": Time.get_ticks_msec() / 1000.0,
		"source": source,
		"kind": kind,
	}
	for key in data:
		entry[key] = data[key]
	print("[DLog] ", JSON.stringify(entry))


static func info(category: String, data: Dictionary = {}) -> void:
	var merged := {"category": category}
	for k in data:
		merged[k] = data[k]
	event("info", merged)
