class_name LogPort
extends RefCounted

## Typed diagnostic-log role port. log_event is a domain telemetry hook:
## production implementations filter stdout output internally without
## suppressing the call.


func log_event(_kind: String, _data: Dictionary = {}, _source: String = "pango") -> void:
	pass


func is_log_enabled() -> bool:
	return false
