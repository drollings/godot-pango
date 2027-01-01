class_name LayoutParseResult
extends RefCounted

## Typed outcome of LevelConfig.parse_layout_typed().

enum Status {
	OK,
	FUTURE_VERSION_REFUSED,
	INVALID,
}

var status: Status = Status.OK
var layout: ParsedLayout = null
var error: String = ""


static func invalid(reason: String, p_status: Status = Status.INVALID) -> LayoutParseResult:
	var result := LayoutParseResult.new()
	result.status = p_status
	result.error = reason
	return result


func is_ok() -> bool:
	return status == Status.OK and layout != null
