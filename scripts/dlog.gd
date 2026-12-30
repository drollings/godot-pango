extends Node

## Diagnostic logging — prints JSON game events to stdout when debug_hud is on.
## Autoload singleton: DLog.

static var _inst: Node = null

func _ready() -> void:
	_inst = self

static func _enabled() -> bool:
	var gm = GameConfig.gm()
	if gm == null:
		return false
	return bool(gm.get("debug_hud"))

static func event(kind: String, data: Dictionary = {}) -> void:
	if not _enabled():
		return
	var entry: Dictionary = {
		"t": Time.get_ticks_msec() / 1000.0,
		"source": "pango",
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
