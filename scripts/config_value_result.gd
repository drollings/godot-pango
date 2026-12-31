class_name ConfigValueResult
extends RefCounted

## Typed result for a single pure config-field decode.

var ok: bool = false
var value: Variant = null
var reason: String = ""


static func success(p_value: Variant) -> ConfigValueResult:
	var result := ConfigValueResult.new()
	result.ok = true
	result.value = p_value
	return result


static func failure(p_reason: String) -> ConfigValueResult:
	var result := ConfigValueResult.new()
	result.ok = false
	result.reason = p_reason
	return result
