class_name ConfigReadResult
extends RefCounted

## Typed result for reading the unified OS config payload.

enum Status {
	OK,
	MISSING,
	CORRUPT,
	FUTURE_VERSION,
}

var status: Status = Status.OK
var payload: Dictionary = {}
var path: String = ""
var reason: String = ""

func is_ok() -> bool:
	return status == Status.OK

func is_missing() -> bool:
	return status == Status.MISSING

func is_protected() -> bool:
	return status == Status.CORRUPT or status == Status.FUTURE_VERSION

func allows_write() -> bool:
	return status == Status.OK or status == Status.MISSING
