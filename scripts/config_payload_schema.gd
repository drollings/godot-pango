class_name ConfigPayloadSchema
extends RefCounted

## Pure deterministic decoders and merge helpers for the unified JSON config
## payload. No file IO and no InputMap mutation happen here; callers apply
## validated values. Unknown keys are preserved by the merge helpers.

const SCHEMA_VERSION := 1
const MAX_SAFE_JSON_INT := 9007199254740991
const MAX_KEYCODE := 2147483647
const GRAPHICS_KEY := "graphics"
const DEFAULT_GRAPHICS_WINDOW_MODE := 0
const DEFAULT_GRAPHICS_RESOLUTION_X := 1280
const DEFAULT_GRAPHICS_RESOLUTION_Y := 960
const MIN_RESOLUTION_DIMENSION := 640
const MAX_RESOLUTION_DIMENSION := 16384
const GRAPHICS_OWNED_KEYS: Array[String] = ["window_mode", "resolution_x", "resolution_y"]


static func decode_int(value: Variant, min_value: int, max_value: int) -> ConfigValueResult:
	if value is bool:
		return ConfigValueResult.failure("boolean is not an integer")
	if value is int:
		var iv: int = int(value)
		if iv < min_value or iv > max_value:
			return ConfigValueResult.failure("integer %d out of range %d..%d" % [iv, min_value, max_value])
		return ConfigValueResult.success(iv)
	if value is float:
		var fv: float = float(value)
		if not is_finite(fv) or fv != floorf(fv):
			return ConfigValueResult.failure("non-integral or non-finite number is not an integer")
		if fv < float(min_value) or fv > float(max_value):
			return ConfigValueResult.failure("integer %s out of range %d..%d" % [str(fv), min_value, max_value])
		return ConfigValueResult.success(int(fv))
	return ConfigValueResult.failure("value of type %s is not an integer" % type_string(typeof(value)))


static func decode_float(value: Variant, min_value: float, max_value: float) -> ConfigValueResult:
	if value is bool:
		return ConfigValueResult.failure("boolean is not a number")
	if value is int or value is float:
		var fv: float = float(value)
		if not is_finite(fv):
			return ConfigValueResult.failure("non-finite number")
		if fv < min_value or fv > max_value:
			return ConfigValueResult.failure("number %s out of range %s..%s" % [str(fv), str(min_value), str(max_value)])
		return ConfigValueResult.success(fv)
	return ConfigValueResult.failure("value of type %s is not a number" % type_string(typeof(value)))


static func decode_bool(value: Variant) -> ConfigValueResult:
	if value is bool:
		return ConfigValueResult.success(bool(value))
	return ConfigValueResult.failure("value of type %s is not a boolean" % type_string(typeof(value)))


static func validate_payload_envelope(payload: Dictionary) -> ConfigValueResult:
	if payload.has("app"):
		if str(payload["app"]) != "pango":
			return ConfigValueResult.failure('app must be "pango" when present')
	if not payload.has("version"):
		return ConfigValueResult.success(SCHEMA_VERSION)
	var decoded: ConfigValueResult = decode_int(payload["version"], 1, MAX_SAFE_JSON_INT)
	if not decoded.ok:
		return ConfigValueResult.failure("invalid version: " + decoded.reason)
	return decoded


static func parse_payload_text(text: String, path: String = "") -> ConfigReadResult:
	var result := ConfigReadResult.new()
	result.path = path
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		result.status = ConfigReadResult.Status.CORRUPT
		result.reason = "invalid JSON or root is not an object"
		return result
	var payload := parsed as Dictionary
	var envelope: ConfigValueResult = validate_payload_envelope(payload)
	if not envelope.ok:
		result.status = ConfigReadResult.Status.CORRUPT
		result.reason = envelope.reason
		return result
	var version: int = int(envelope.value)
	if version > SCHEMA_VERSION:
		result.status = ConfigReadResult.Status.FUTURE_VERSION
		result.reason = "config version %d is newer than supported %d" % [version, SCHEMA_VERSION]
		return result
	result.status = ConfigReadResult.Status.OK
	result.payload = payload
	return result


static func valid_key_dicts(value: Variant) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not (value is Array):
		return out
	var seen: Dictionary = {}
	for entry in value as Array:
		if not (entry is Dictionary):
			continue
		var d := entry as Dictionary
		var physical_raw: Variant = d["physical_keycode"] if d.has("physical_keycode") else null
		var keycode_raw: Variant = d["keycode"] if d.has("keycode") else null
		var physical: ConfigValueResult = decode_int(physical_raw, 0, MAX_KEYCODE)
		var keycode: ConfigValueResult = decode_int(keycode_raw, 0, MAX_KEYCODE)
		if not physical.ok or not keycode.ok:
			continue
		var pk: int = int(physical.value)
		var kk: int = int(keycode.value)
		if pk <= 0 and kk <= 0:
			continue
		var pair_key: String = "%d:%d" % [pk, kk]
		if seen.has(pair_key):
			continue
		seen[pair_key] = true
		out.append({"physical_keycode": pk, "keycode": kk})
	return out


static func has_valid_keyboard_entries(value: Variant) -> bool:
	return not valid_key_dicts(value).is_empty()


static func merge_settings(existing_section: Variant, updates: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	if existing_section is Dictionary:
		out = (existing_section as Dictionary).duplicate(true)
	for k in updates:
		out[k] = updates[k]
	return out


static func merge_keybindings(existing_section: Variant, updates: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	if existing_section is Dictionary:
		out = (existing_section as Dictionary).duplicate(true)
	for k in updates:
		var incoming: Variant = updates[k]
		var existing_value: Variant = out[k] if out.has(k) else null
		if existing_value is Dictionary and incoming is Array:
			var merged: Dictionary = (existing_value as Dictionary).duplicate(true)
			merged["events"] = incoming
			out[k] = merged
		elif existing_value is Dictionary and incoming is Dictionary:
			var merged2: Dictionary = (existing_value as Dictionary).duplicate(true)
			for mk in incoming:
				merged2[mk] = (incoming as Dictionary)[mk]
			out[k] = merged2
		else:
			out[k] = incoming
	return out


static func merge_graphics(existing_section: Variant, updates: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	if existing_section is Dictionary:
		out = (existing_section as Dictionary).duplicate(true)
	for k in GRAPHICS_OWNED_KEYS:
		if updates.has(k):
			out[k] = updates[k]
	return out


static func decode_graphics_section(raw_graphics: Variant) -> Dictionary:
	if not (raw_graphics is Dictionary):
		return {
			"window_mode": DEFAULT_GRAPHICS_WINDOW_MODE,
			"resolution_x": DEFAULT_GRAPHICS_RESOLUTION_X,
			"resolution_y": DEFAULT_GRAPHICS_RESOLUTION_Y,
		}
	var gd := raw_graphics as Dictionary
	var mode_decoded: ConfigValueResult = decode_int(gd["window_mode"] if gd.has("window_mode") else null, 0, 2)
	var x_decoded: ConfigValueResult = decode_int(gd["resolution_x"] if gd.has("resolution_x") else null, MIN_RESOLUTION_DIMENSION, MAX_RESOLUTION_DIMENSION)
	var y_decoded: ConfigValueResult = decode_int(gd["resolution_y"] if gd.has("resolution_y") else null, MIN_RESOLUTION_DIMENSION, MAX_RESOLUTION_DIMENSION)
	return {
		"window_mode": int(mode_decoded.value) if mode_decoded.ok else DEFAULT_GRAPHICS_WINDOW_MODE,
		"resolution_x": int(x_decoded.value) if x_decoded.ok else DEFAULT_GRAPHICS_RESOLUTION_X,
		"resolution_y": int(y_decoded.value) if y_decoded.ok else DEFAULT_GRAPHICS_RESOLUTION_Y,
	}
