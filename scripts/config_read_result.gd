class_name ConfigReadResult
extends RefCounted

## Typed result for reading the unified OS config payload.

enum Status {
	OK,
	MISSING,
	CORRUPT,
	FUTURE_VERSION,
	IO_ERROR,
}

var status: Status = Status.OK
var payload: Dictionary = {}
var path: String = ""
var reason: String = ""


func is_ok() -> bool:
	return status == Status.OK


static func status_is_protected(value: int) -> bool:
	return value == Status.CORRUPT or value == Status.FUTURE_VERSION or value == Status.IO_ERROR


func is_protected() -> bool:
	return status_is_protected(status)


func allows_write() -> bool:
	return status == Status.OK or status == Status.MISSING
